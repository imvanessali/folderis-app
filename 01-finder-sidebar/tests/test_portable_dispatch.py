"""No network, developer runtime, timers or user data required."""
import argparse
import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

SOURCE = Path(__file__).resolve().parents[1] / "skills" / "skills.py"


class PortableDispatchTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.runtime = self.root / "程序 Folderis" / "runtime"
        self.work = self.root / "中文 user's folder"
        self.work.mkdir()
        (self.runtime / "skills").mkdir(parents=True)
        (self.runtime / "SKILLS_VERSION").write_text("test")
        self.script = self.runtime / "skills" / "skills.py"
        shutil.copyfile(SOURCE, self.script)
        spec = importlib.util.spec_from_file_location("test_skills", self.script)
        self.skills = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.skills)

    def dispatch(self, request, *files):
        buf = io.StringIO()
        args = argparse.Namespace(request=request, files=list(map(str, files)))
        # A matching operation must not enumerate siblings, even on slow shares.
        with mock.patch.object(Path, "rglob", side_effect=AssertionError("parent scan")), \
                contextlib.redirect_stdout(buf):
            self.skills.cmd_local_dispatch(args)
        return json.loads(buf.getvalue().rsplit("__FOLDERIS_LOCAL_RESULT__", 1)[1])

    def test_only_reserved_files_are_returned_and_collisions_versioned(self):
        source = self.work / "清理.txt"
        source.write_bytes(b"abc   \n")
        untouched = self.work / "另一个.txt"
        untouched.write_bytes(b"other   \n")
        previous = self.work / "清理_cleaned.txt"
        previous.write_bytes(b"keep")
        result = self.dispatch("清理行尾空格", source)
        self.assertTrue(result["success"], result)
        self.assertEqual(result["outputs"], [str(self.work / "清理_cleaned_2.txt")])
        self.assertEqual(set(result["timing_ms"]), {"match", "prepare", "child", "result"})
        self.assertEqual(source.read_bytes(), b"abc   \n")
        self.assertEqual(previous.read_bytes(), b"keep")
        self.assertEqual(untouched.read_bytes(), b"other   \n")
        self.assertFalse((self.work / "另一个_cleaned.txt").exists())

    def test_csv_preview_is_a_successful_local_result_without_artifacts(self):
        csv = self.work / "例子.csv"
        csv.write_bytes(b"a,b\n1,2\n")
        result = self.dispatch("检查 CSV 的行数和表头", csv)
        self.assertTrue(result["success"])
        self.assertEqual(result["outputs"], [])
        self.assertIn("2 行", result["details"])

    def test_package_uses_its_own_helpers_and_never_compiles_on_missing_binary(self):
        with mock.patch.object(self.skills, "IS_WIN", False):
            with self.assertRaises(SystemExit), contextlib.redirect_stderr(io.StringIO()):
                self.skills.helper("ocr")
            tool = self.runtime / "bin" / "ocr"
            tool.parent.mkdir()
            tool.write_bytes(b"test")
            tool.chmod(0o755)
            self.assertEqual(self.skills.helper("ocr"), [str(tool)])
        with mock.patch.object(self.skills, "IS_WIN", True):
            self.assertEqual(self.skills.tool_path("ffmpeg"),
                             self.skills.SUPPORT_DIR / "bin" / "ffmpeg.exe")

    @unittest.skipUnless(sys.platform == "darwin" and os.getenv("FOLDERIS_TEST_RUNTIME"),
                         "set FOLDERIS_TEST_RUNTIME to the staged runtime for the native DPI test")
    def test_pdf_resolution_independent_of_screen_scale(self):
        from pypdf import PdfWriter
        from PIL import Image
        pdf = self.work / "页面.pdf"
        writer = PdfWriter()
        writer.add_blank_page(72, 72)
        writer.add_blank_page(144, 72)
        writer.write(str(pdf))
        helper = Path(os.environ["FOLDERIS_TEST_RUNTIME"]) / "bin" / "pdfrender"
        subprocess.run([str(helper), str(pdf), str(self.work), "png", "150", "2"], check=True)
        self.assertFalse((self.work / "page_001.png").exists())
        with Image.open(self.work / "page_002.png") as image:
            self.assertEqual(image.size, (300, 150))
