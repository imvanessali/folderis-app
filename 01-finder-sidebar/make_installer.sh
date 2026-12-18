#!/bin/bash
# Legacy ZIP entry point. Archive only an already notarized self-contained app.
# Never ship an install.command or change quarantine/permissions on user files.
set -euo pipefail
cd "$(dirname "$0")"
app="${APP_SOURCE:-dist/Folderis.app}"
out="dist/Folderis-安装包.zip"
if [ -e "$out" ]; then
  echo "Output already exists: $out" >&2
  exit 1
fi
rt="$app/Contents/Resources/runtime"
if [ ! -x "$rt/python/bin/python3" ] || [ ! -s "$rt/SKILLS_VERSION" ] ||
   [ ! -s "$rt/skills/skills.py" ] || [ ! -s "$rt/skills/catalog.txt" ]; then
  echo "Missing embedded runtime. Build a signed app with make_release_matrix.sh first." >&2
  exit 1
fi
for tool in doc2pdf nobg ocr pdfmark pdfrender qr transcribe ffmpeg ffprobe pngquant; do
  [ -x "$rt/bin/$tool" ] || { echo "Missing helper: $tool" >&2; exit 1; }
done
codesign --verify --deep --strict "$app"
xcrun stapler validate "$app"
spctl --assess --type execute "$app"
mkdir -p dist
ditto -c -k --sequesterRsrc --keepParent "$app" "$out"
echo "Created $out"
