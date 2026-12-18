#!/bin/bash
# Stage an offline runtime into a NEW directory. Never write to the source cache.
set -euo pipefail
cd "$(dirname "$0")"
src="${RUNTIME_SRC:?Set RUNTIME_SRC to a prepared runtime directory}"
dest="${1:?Pass a new runtime destination}"
arch="${ARCH:-arm64}"
case "$arch" in
  arm64) python="$src/pyrt/python"; media="$src" ;;
  x86_64) python="$src/pyrt-x64/python"; media="$src/intel" ;;
  *) echo "Unsupported ARCH: $arch" >&2; exit 1 ;;
esac
# A previously packaged runtime is also a valid, read-only dependency source.
if [ -x "$src/python/bin/python3" ]; then
  python="$src/python"
  media="$src/bin"
fi
pngquant="$media/pngquant"
[ -f "$pngquant" ] || pngquant="$src/pngquant"

require_arch() {
  if ! lipo "$1" -verify_arch "$arch"; then
    echo "Missing or incompatible $arch binary: $1" >&2
    exit 1
  fi
}
for binary in "$python/bin/python3" "$media/ffmpeg" "$media/ffprobe" "$pngquant"; do
  require_arch "$binary"
done
# Reject local Homebrew/developer dependencies even if they exist here.
deps=$(otool -arch "$arch" -L "$python/bin/python3" "$media/ffmpeg" "$media/ffprobe" "$pngquant")
if printf '%s\n' "$deps" | grep -E '^[[:space:]]+/(opt|usr/local|Users|private|Library)/'; then
  echo "Non-portable dependency in bundled executable" >&2
  exit 1
fi
mkdir "$dest"
mkdir "$dest/bin" "$dest/skills"
cp -R "$python" "$dest/python"
cp "$media/ffmpeg" "$media/ffprobe" "$pngquant" "$dest/bin/"
chmod +x "$dest/bin/"*
# Compact Python distributions can include unused links to stripped tools.
while IFS= read -r -d '' link; do
  [ -e "$link" ] || rm "$link"
done < <(find "$dest/python" -type l -print0)
"$dest/python/bin/python3" -I -B -c '
import encodings, openpyxl, pyzipper, xlrd, PIL.Image, pypdf, docx, chardet, pillow_heif
print("Embedded Python imports OK")
'

# Ship all helpers called by skills.py. End users do not need swift or Xcode.
for name in doc2pdf nobg ocr pdfmark pdfrender qr transcribe; do
  set -- -O -target "$arch-apple-macosx13.0" "skills/$name.swift" -o "$dest/bin/$name"
  if [ "$name" = transcribe ]; then
    set -- "$@" -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist \
      -Xlinker skills/transcribe-Info.plist
  fi
  xcrun swiftc "$@"
  require_arch "$dest/bin/$name"
done
cp skills/skills.py skills/catalog.txt "$dest/skills/"
(
  for file in "$dest/skills/"*; do
    printf '%s\0' "$(basename "$file")"
    cat "$file"
  done
) | shasum -a 256 | awk '{print $1}' > "$dest/SKILLS_VERSION"
date +%Y%m%d%H%M%S > "$dest/VERSION"
