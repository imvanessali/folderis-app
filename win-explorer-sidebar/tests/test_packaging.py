import hashlib
import importlib.util
from pathlib import Path
import struct
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("verify_payload", ROOT / "verify_payload.py")
verify = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(verify)


class WindowsPackagingTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / "Windows 用户"
        self.root.mkdir()
        self.pe = b"MZ" + bytes(58) + struct.pack("<I", 64) + b"PE\0\0\x64\x86"

    def test_wrong_architecture(self):
        exe = self.root / "python.exe"
        exe.write_bytes(self.pe)
        verify.check_x64(exe)
        exe.write_bytes(self.pe[:-2] + b"\x4c\x01")
        with self.assertRaisesRegex(ValueError, "x64"):
            verify.check_x64(exe)

    def test_stale_skill_and_missing_dependency(self):
        py = self.root / "python"
        packages = py / "Lib/site-packages"
        packages.mkdir(parents=True)
        for name in ["python.exe", "python3.dll", "python312.dll", "vcruntime140.dll",
                     "vcruntime140_1.dll", "msvcp140.dll"]:
            (py / name).write_bytes(self.pe)
        with zipfile.ZipFile(py / "python312.zip", "w") as z:
            z.writestr("encodings/__init__.pyc", b"fake")
        (py / "python312._pth").write_text("python312.zip\n.\nLib/site-packages\nimport site\n")
        for name in ("PIL openpyxl pypdf xlrd pyzipper chardet docx pillow_heif pymupdf "
                     "qrcode zxingcpp win32com Cryptodome").split():
            (packages / name).mkdir()
            (packages / name / "__init__.py").write_bytes(b"#")
        (packages / "winocr.py").write_bytes(b"#")
        for name in ("PIL/_imaging.cp312-win_amd64.pyd", "pymupdf/_extra.pyd",
                     "pymupdf/_mupdf.pyd", "pymupdf/mupdfcpp64.dll", "zxingcpp/zxingcpp.pyd"):
            (packages / name).write_bytes(self.pe)
        skills = self.root / "skills"
        skills.mkdir()
        digest = hashlib.sha256()
        for name in ["catalog.txt", "skills.py"]:
            data = (ROOT.parent / "01-finder-sidebar/skills" / name).read_bytes()
            (skills / name).write_bytes(data)
            digest.update(name.encode() + b"\0" + data)
        (self.root / "SKILLS_VERSION").write_text(digest.hexdigest())
        verify.check_runtime(self.root)
        stable_abi = py / "python3.dll"
        stable_abi.rename(py / "saved.dll")
        with self.assertRaisesRegex(ValueError, "python3.dll"):
            verify.check_runtime(self.root)
        stable_abi.write_bytes(self.pe[:-2] + b"\x4c\x01")
        with self.assertRaisesRegex(ValueError, "x64"):
            verify.check_runtime(self.root)
        stable_abi.write_bytes(self.pe)
        # A WinRT-private copy cannot satisfy other extension modules.
        (packages / "winrt").mkdir()
        (py / "msvcp140.dll").rename(packages / "winrt/msvcp140.dll")
        with self.assertRaisesRegex(ValueError, "msvcp140.dll"):
            verify.check_runtime(self.root)
        (py / "msvcp140.dll").write_bytes(self.pe)
        zxing = packages / "zxingcpp/zxingcpp.pyd"
        zxing.write_bytes(self.pe[:-2] + b"\x4c\x01")
        with self.assertRaisesRegex(ValueError, "x64"):
            verify.check_runtime(self.root)
        zxing.write_bytes(self.pe)
        (skills / "skills.py").write_bytes(b"old")
        with self.assertRaisesRegex(ValueError, "Stale"):
            verify.check_runtime(self.root)
        (py / "python312.dll").write_bytes(b"")
        with self.assertRaisesRegex(ValueError, "python312.dll"):
            verify.check_runtime(self.root)

    def test_uninstall_only_lists_package_files(self):
        (self.root / "runtime").mkdir()
        (self.root / "runtime/test.txt").write_bytes(b"x")
        manifest = self.root.parent / "files.nsh"
        verify.write_uninstall(self.root, manifest)
        self.assertEqual(manifest.read_text(encoding="utf-8-sig").splitlines(), [
            r'Delete "$INSTDIR\runtime\test.txt"', r'RMDir "$INSTDIR\runtime"'])
        (self.root / "$bad").write_bytes(b"x")
        with self.assertRaises(ValueError):
            verify.write_uninstall(self.root, manifest)
