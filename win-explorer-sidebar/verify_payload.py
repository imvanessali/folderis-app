#!/usr/bin/env python3
"""Offline Windows installer preflight. No execution of target binaries."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import zipfile


def required(path):
    if not path.is_file() or not path.stat().st_size:
        raise ValueError(f"Missing or empty payload file: {path}")
    return path


def check_x64(path):
    with required(path).open("rb") as stream:
        header = stream.read(64)
        if len(header) == 64 and header[:2] == b"MZ":
            stream.seek(struct.unpack_from("<I", header, 60)[0])
            if stream.read(6) == b"PE\0\0\x64\x86":
                return
    raise ValueError(f"Expected Windows x64 binary: {path}")


def check_runtime(root):
    python = root / "python"
    # Stable-ABI extensions load python3.dll, which forwards to python312.dll.
    for binary in ("python.exe", "python3.dll", "python312.dll", "vcruntime140.dll",
                   "vcruntime140_1.dll", "msvcp140.dll"):
        check_x64(python / binary)
    with zipfile.ZipFile(required(python / "python312.zip")) as library:
        if not any(name.startswith("encodings/__init__.") for name in library.namelist()):
            raise ValueError("Embedded Python lacks encodings")
    pth = required(python / "python312._pth").read_text().replace("\\", "/").splitlines()
    if not {"python312.zip", ".", "Lib/site-packages", "import site"}.issubset(pth):
        raise ValueError("Invalid embedded Python module search path")
    packages = python / "Lib/site-packages"
    for name in ("PIL", "openpyxl", "pypdf", "xlrd", "pyzipper", "chardet", "docx",
                 "pillow_heif", "pymupdf", "qrcode", "zxingcpp", "win32com", "Cryptodome"):
        required(packages / name / "__init__.py")
    required(packages / "winocr.py")
    for binary in ("PIL/_imaging.cp312-win_amd64.pyd", "pymupdf/_extra.pyd",
                   "pymupdf/_mupdf.pyd", "pymupdf/mupdfcpp64.dll", "zxingcpp/zxingcpp.pyd"):
        check_x64(packages / binary)
    digest = hashlib.sha256()
    for name in ("catalog.txt", "skills.py"):
        content = required(root / "skills" / name).read_bytes()
        if content != (Path(__file__).resolve().parents[1] / "01-finder-sidebar/skills" / name).read_bytes():
            raise ValueError(f"Stale skill source: {name}")
        digest.update(name.encode() + b"\0" + content)
    if digest.hexdigest() != required(root / "SKILLS_VERSION").read_text().strip():
        raise ValueError("SKILLS_VERSION does not match the bundled files")


def check_payload(root, version, build):
    for name in ("Folderis.exe", "coreclr.dll", "hostfxr.dll", "hostpolicy.dll", "wpfgfx_cor3.dll"):
        check_x64(root / name)
    required(root / "PresentationFramework.dll")
    required(root / "Folderis.deps.json")
    config = json.loads(required(root / "Folderis.runtimeconfig.json").read_text(encoding="utf-8-sig"))
    frameworks = {f["name"] for f in config["runtimeOptions"].get("includedFrameworks", [])}
    if not {"Microsoft.NETCore.App", "Microsoft.WindowsDesktop.App"}.issubset(frameworks):
        raise ValueError("Expected a self-contained .NET Windows Desktop build")
    # AssemblyInformationalVersion is a length-prefixed UTF-8 custom attribute.
    info = f"{version}+{build}".encode()
    if bytes([len(info)]) + info not in required(root / "Folderis.dll").read_bytes():
        raise ValueError(f"Expected Folderis.dll version {version}+{build}")
    check_runtime(root / "runtime")


def write_uninstall(root, output):
    # Generate literal paths for the uninstaller. Do not recursively delete a
    # user-selected folder, which can also contain unrelated files.
    lines = []
    directories = []
    for entry in sorted(root.rglob("*")):
        name = str(entry.relative_to(root)).replace("/", "\\")
        if any(c in name for c in '"$*?\r\n:') or entry.is_symlink():
            raise ValueError(f"Invalid installer path: {name}")
        if entry.is_dir():
            directories.append(name)
        else:
            lines.append(f'Delete "$INSTDIR\\{name}"')
    lines.extend(f'RMDir "$INSTDIR\\{name}"' for name in reversed(directories))
    output.write_text("\n".join(lines) + "\n", encoding="utf-8-sig")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("version")
    parser.add_argument("build")
    parser.add_argument("--uninstall", type=Path)
    args = parser.parse_args()
    check_payload(args.root, args.version, args.build)
    if args.uninstall:
        write_uninstall(args.root, args.uninstall)
    print(f"Verified Windows x64 payload {args.version}+{args.build}")
