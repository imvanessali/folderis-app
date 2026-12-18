#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

DOTNET="${DOTNET:-$HOME/.dotnet/dotnet}"
if [ ! -x "$DOTNET" ]; then
  DOTNET=$(command -v dotnet || true)
fi
[ -x "$DOTNET" ] || { echo "Missing .NET SDK: $DOTNET"; exit 1; }
MAKENSIS="${MAKENSIS:-$(command -v makensis || true)}"
INSTALLER_MODE="${INSTALLER_MODE:-auto}"

# 应用版本单一来源：这里的 FOLDERIS_APP_VERSION 同时喂给
# csproj（-p:Version → AssemblyVersion，版本公告比对的就是它）
# 和 makensis（-DAPP_VERSION → 安装器资源版本与卸载项 DisplayVersion）。
DEFAULT_APP_VERSION=$(python3 -c 'import json; print(json.load(open("../version.json"))["app_version"])')
DEFAULT_BUILD_VERSION=$(python3 -c 'import json; print(json.load(open("../version.json"))["build_version"])')
if [ -z "${FOLDERIS_APP_VERSION:-}" ]; then
  echo "" >&2
  echo "⚠️  FOLDERIS_APP_VERSION 未设置，使用 version.json 默认值 ${DEFAULT_APP_VERSION}。" >&2
  echo "   若线上已经是这个版本，版本公告会判定「无更新」，发出去等于没发。" >&2
  echo "   正式发布请显式指定版本号。" >&2
fi
APP_VERSION="${FOLDERIS_APP_VERSION:-$DEFAULT_APP_VERSION}"
# 版本命令同步的根 manifest 是两端默认值；环境变量仍可用于一次性候选构建。
BUILD_VERSION="${FOLDERIS_BUILD_VERSION:-$DEFAULT_BUILD_VERSION}"
[[ "$APP_VERSION" =~ ^[0-9]+(\.[0-9]+){1,3}$ ]] || {
  echo "FOLDERIS_APP_VERSION must look like 1.2 / 1.2.3 / 1.2.3.4: $APP_VERSION" >&2; exit 1; }
[[ "$BUILD_VERSION" =~ ^[0-9]{8}\.[1-9][0-9]*$ ]] || { echo "Invalid build version" >&2; exit 1; }
# VIProductVersion 必须是四段，补齐 .0
APP_VERSION_FULL="$APP_VERSION"
while [ "$(echo "$APP_VERSION_FULL" | tr -cd '.' | wc -c | tr -d ' ')" -lt 3 ]; do
  APP_VERSION_FULL="$APP_VERSION_FULL.0"
done
case "$INSTALLER_MODE" in
  auto|nsis|dotnet) ;;
  *) echo "INSTALLER_MODE must be auto, nsis, or dotnet"; exit 1 ;;
esac

# Authenticode 签名（QA 2026-07-23 D3）：提供 FOLDERIS_SIGN_PFX（.pfx 路径）
# 和 FOLDERIS_SIGN_PASSWORD 即对内部 App EXE 与安装器签名；
# FOLDERIS_SIGN_REQUIRE=1 时缺证书直接失败（发布件必须签名）。
SIGN_PFX="${FOLDERIS_SIGN_PFX:-}"
SIGN_PASSWORD="${FOLDERIS_SIGN_PASSWORD:-}"
SIGN_TIMESTAMP_URL="${FOLDERIS_SIGN_TIMESTAMP_URL:-http://timestamp.digicert.com}"
SIGN_REQUIRE="${FOLDERIS_SIGN_REQUIRE:-0}"
if [ "${FOLDERIS_OFFLINE:-0}" = 1 ] && [ -n "$SIGN_PFX" ]; then
  echo "Offline builds cannot use network timestamp signing. Unset FOLDERIS_SIGN_PFX." >&2
  exit 1
fi
if [ -n "$SIGN_PFX" ]; then
  [ -f "$SIGN_PFX" ] || { echo "FOLDERIS_SIGN_PFX not found: $SIGN_PFX" >&2; exit 1; }
  command -v osslsigncode >/dev/null || { echo "Missing osslsigncode: brew install osslsigncode" >&2; exit 1; }
elif [ "$SIGN_REQUIRE" = "1" ]; then
  echo "FOLDERIS_SIGN_REQUIRE=1 but FOLDERIS_SIGN_PFX is not set; release artifacts must be Authenticode signed." >&2
  exit 1
fi

sign_file() {
  local file="$1"
  [ -n "$SIGN_PFX" ] || return 0
  osslsigncode sign -pkcs12 "$SIGN_PFX" ${SIGN_PASSWORD:+-pass "$SIGN_PASSWORD"} \
    -n "Folderis" -i "https://folderis.app" \
    -t "$SIGN_TIMESTAMP_URL" -h sha256 \
    -in "$file" -out "$file.signed"
  mv "$file.signed" "$file"
  osslsigncode verify -in "$file" >/dev/null
  echo "Signed: $file"
}

PROJECT="src/Sider/Sider.csproj"
DIST="dist"
RID="win-x64"
RUNTIME="runtime-cache/$RID/runtime"
SETUP_PROJECT="src/Setup/Setup.csproj"
SETUP_PAYLOAD="src/Setup/payload.zip"
export DOTNET_CLI_WORKLOAD_UPDATE_NOTIFY_DISABLE=1
publish_dotnet() {
  if [ "${FOLDERIS_OFFLINE:-0}" = 1 ]; then
    mkdir -p "$DIST/empty-source"
    "$DOTNET" publish "$@" --source "$PWD/$DIST/empty-source" -p:NuGetAudit=false
  else
    "$DOTNET" publish "$@"
  fi
}

rm -rf "$DIST/full-$RID"
mkdir -p "$DIST"
if [ -e "$SETUP_PAYLOAD" ]; then
  echo "Refusing to overwrite existing $SETUP_PAYLOAD" >&2
  exit 1
fi
trap 'rm -f "$SETUP_PAYLOAD"' EXIT

publish_app() {
  local output="$1"
  shift
  publish_dotnet "$PROJECT" -c Release -r "$RID" --self-contained true \
    -p:PublishSingleFile=false -p:DebugType=None -p:DebugSymbols=false \
    -p:Version="$APP_VERSION" -p:FolderisBuild="$BUILD_VERSION" \
    -o "$output" "$@"
  cp -R "$RUNTIME" "$output/runtime"
  # PyMuPDF and ZXing load MSVCP140 outside WinRT. Put the wheel's
  # redistributable beside python.exe in the new payload, not in the cache.
  local py="$output/runtime/python"
  if [ ! -e "$py/msvcp140.dll" ] && [ -f "$py/Lib/site-packages/winrt/msvcp140.dll" ]; then
    cp "$py/Lib/site-packages/winrt/msvcp140.dll" "$py/msvcp140.dll"
  fi
}

build_setup() {
  local payload_dir="$1"
  local setup_name="$2"
  local app_name="$3"
  local app_exe="$4"
  local app_id="$5"
  local root
  root="$(pwd)"
  "$MAKENSIS" -V2 \
    "-DAPP_VERSION=$APP_VERSION" \
    "-DAPP_VERSION_FULL=$APP_VERSION_FULL" \
    "-DAPP_NAME=$app_name" \
    "-DAPP_EXE=$app_exe" \
    "-DAPP_ID=$app_id" \
    "-DUNINSTALL_FILES=$root/$DIST/uninstall-files.nsh" \
    "-DPAYLOAD_DIR=$root/$payload_dir" \
    "-DOUTPUT_FILE=$root/$DIST/$setup_name.exe" \
    "-DAPP_ICON=$root/src/Sider/Assets/app.ico" \
    installer.nsi
}

build_dotnet_setup() {
  local payload_dir="$1"
  local setup_name="$2"
  local assembly_name="$3"
  local output_dir="$4"

  rm -f "$SETUP_PAYLOAD"
  (
    cd "$payload_dir"
    zip -qry "$(pwd)/../../src/Setup/payload.zip" .
  )
  rm -rf "$output_dir"
  publish_dotnet "$SETUP_PROJECT" -c Release -r "$RID" --self-contained true \
    -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:DebugType=None -p:DebugSymbols=false \
    -p:Version="$APP_VERSION" \
    -p:SetupName="$assembly_name" -o "$output_dir"
  cp "$output_dir/$assembly_name.exe" "$DIST/$setup_name.exe"
  rm -f "$SETUP_PAYLOAD"
}

./prepare_windows_runtime.sh

publish_app "$DIST/full-$RID"
python3 verify_payload.py "$DIST/full-$RID" "$APP_VERSION" "$BUILD_VERSION" \
  --uninstall "$DIST/uninstall-files.nsh"
sign_file "$DIST/full-$RID/Folderis.exe"

if [ "$INSTALLER_MODE" != "dotnet" ] && [ -x "$MAKENSIS" ]; then
  if build_setup "$DIST/full-$RID" "Folderis-Setup" "Folderis" "Folderis.exe" "Folderis"; then
    sign_file "$DIST/Folderis-Setup.exe"
    echo "Built NSIS installer."
  elif [ "$INSTALLER_MODE" = "nsis" ]; then
    echo "NSIS installer build failed." >&2
    exit 1
  else
    echo "NSIS installer build failed; building the .NET fallback installer." >&2
    rm -f "$DIST/Folderis-Setup.exe"
    INSTALLER_MODE="dotnet"
  fi
elif [ "$INSTALLER_MODE" = "nsis" ]; then
  echo "Missing NSIS compiler: brew install nsis" >&2
  exit 1
else
  INSTALLER_MODE="dotnet"
fi

if [ "$INSTALLER_MODE" = "dotnet" ]; then
  build_dotnet_setup "$DIST/full-$RID" "Folderis-Setup" "Folderis-Setup" ".setup-build/full"
  sign_file "$DIST/Folderis-Setup.exe"
fi

# 带版本号的正式产物名：Folderis-Setup-<版本>.exe（与 macOS 端同一套约定）。
# 保留不带版本号的 Folderis-Setup.exe，QA 脚本与既有文档仍按老名字取。
RELEASE_INSTALLER="$DIST/Folderis-Setup-$APP_VERSION.exe"
cp "$DIST/Folderis-Setup.exe" "$RELEASE_INSTALLER"

if [ -z "$SIGN_PFX" ]; then
  echo "" >&2
  echo "⚠️  UNSIGNED BUILD: installers and app EXEs have no Authenticode signature" >&2
  echo "   and will trigger Unknown Publisher / SmartScreen warnings." >&2
  echo "   Set FOLDERIS_SIGN_PFX / FOLDERIS_SIGN_PASSWORD to sign release artifacts" >&2
  echo "   (FOLDERIS_SIGN_REQUIRE=1 makes signing mandatory)." >&2
fi

# Keep unsigned/test packages in dist. Never replace an earlier release.
if [ -z "$SIGN_PFX" ] || [ "${FOLDERIS_TEST_BUILD:-0}" = 1 ]; then
  echo "Local installer only: $RELEASE_INSTALLER"
  exit 0
fi
RELEASE_DIR="../Release/$BUILD_VERSION"
if [ -e "$RELEASE_DIR/Folderis-Setup.exe" ] || [ -e "$RELEASE_DIR/Folderis-Windows-x64-SHA256.txt" ]; then
  echo "Release already exists: $RELEASE_DIR" >&2
  exit 1
fi
mkdir -p "$RELEASE_DIR"
cp "$DIST/Folderis-Setup.exe" "$RELEASE_DIR/"
(
  cd "$RELEASE_DIR"
  shasum -a 256 Folderis-Setup.exe
) > "$RELEASE_DIR/Folderis-Windows-x64-SHA256.txt"

echo "Windows release artifacts are in $RELEASE_DIR (version $APP_VERSION, build $BUILD_VERSION)"
echo "通知用户更新：改 announce/public/announce.json 的 win.version 与下载页，跑根目录 publish_notice.sh。"
