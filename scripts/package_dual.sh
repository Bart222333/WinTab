#!/usr/bin/env bash
# BenTab 双架构打包脚本：产出 dist/BenTab.app（ARM64 专用）、dist/BenTab-arm64.app.zip 与 dist/BenTab-Universal.app.zip
# 注意：所有分发压缩包解压后的顶层目录均为 BenTab.app（不带 -Universal 后缀）
# 用法：./scripts/package_dual.sh [--build]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

SRC_APP="$ROOT_DIR/DerivedData/Build/Products/Release/WinTab.app"
DIST_DIR="$ROOT_DIR/dist"
ARM_APP="$DIST_DIR/BenTab.app"
ARM_ZIP="$DIST_DIR/BenTab-arm64.app.zip"
UNI_ZIP="$DIST_DIR/BenTab-Universal.app.zip"
SIGN_SCRIPT="$HOME/.config/codesigning/sign-local.sh"

DO_BUILD=0
for arg in "$@"; do
  case "$arg" in
    --build) DO_BUILD=1 ;;
    *) echo "用法: $0 [--build]" >&2; exit 1 ;;
  esac
done

# 若显式要求 --build，或产物不存在，或源码/资源比产物更新，则执行 xcodebuild
if [ "$DO_BUILD" = "1" ] || [ ! -d "$SRC_APP" ] || [ -n "$(find "$ROOT_DIR/src" "$ROOT_DIR/resources" "$ROOT_DIR/Info.plist" -newer "$SRC_APP/Contents/MacOS/WinTab" -print -quit 2>/dev/null || true)" ]; then
  echo "==> 编译 Release (Universal)..."
  xcodebuild -project WinTab.xcodeproj -scheme Release -configuration Release -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO
fi

[ -d "$SRC_APP" ] || { echo "错误：未找到 $SRC_APP" >&2; exit 1; }
[ -x "$SIGN_SCRIPT" ] || { echo "错误：未找到固定签名脚本 $SIGN_SCRIPT" >&2; exit 1; }

mkdir -p "$DIST_DIR"
# 清理历史残留旧名包与临时目录
rm -rf "$DIST_DIR"/WinTab* "$DIST_DIR"/BenTab-Universal.app

STAGE_UNI_DIR="$(mktemp -d "${TMPDIR:-/tmp}/bentab-universal.XXXXXX")"
trap 'rm -rf "$STAGE_UNI_DIR"' EXIT
UNI_STAGE_APP="$STAGE_UNI_DIR/BenTab.app"

echo "==> 组装通用双架构包（临时目录 BenTab.app）..."
ditto "$SRC_APP" "$UNI_STAGE_APP"

echo "==> 复制并瘦身 ARM64 专用包 → $(basename "$ARM_APP")..."
rm -rf "$ARM_APP"
ditto "$SRC_APP" "$ARM_APP"

python3 - "$ARM_APP" <<'PYEOF'
import os, subprocess, sys

app = sys.argv[1]
thinned = 0
saved = 0
for root, _, files in os.walk(app):
    for fn in files:
        p = os.path.join(root, fn)
        if os.path.islink(p):
            continue
        try:
            with open(p, "rb") as f:
                magic = f.read(4)
        except OSError:
            continue
        if magic not in (b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca"):
            continue
        try:
            archs = subprocess.check_output(["lipo", "-archs", p], text=True, stderr=subprocess.DEVNULL).split()
        except Exception:
            continue
        if "arm64" in archs and len(archs) > 1:
            old_sz = os.path.getsize(p)
            tmp = p + ".arm64"
            res = subprocess.run(["lipo", p, "-thin", "arm64", "-output", tmp], capture_output=True)
            if res.returncode == 0 and os.path.exists(tmp):
                st = os.stat(p)
                os.replace(tmp, p)
                os.chmod(p, st.st_mode)
                thinned += 1
                saved += (old_sz - os.path.getsize(p))
            elif os.path.exists(tmp):
                os.remove(tmp)
print(f"  BenTab.app 已瘦身 {thinned} 个通用二进制，释放 {saved / 1024 / 1024:.1f} MB")
PYEOF

echo "==> 固定本地证书签名（Peter Local Code Signing）..."
"$SIGN_SCRIPT" "$ARM_APP"
"$SIGN_SCRIPT" "$UNI_STAGE_APP"

echo "==> 打包分发压缩包 $(basename "$ARM_ZIP") 与 $(basename "$UNI_ZIP")..."
rm -f "$ARM_ZIP" "$UNI_ZIP"
ditto -c -k --sequesterRsrc --keepParent "$ARM_APP" "$ARM_ZIP"
ditto -c -k --sequesterRsrc --keepParent "$UNI_STAGE_APP" "$UNI_ZIP"

echo "==> 完成："
echo "  ARM64 .app:   $ARM_APP ($(lipo -archs "$ARM_APP/Contents/MacOS/WinTab"))"
echo "  ARM64 .zip:   $ARM_ZIP"
echo "  通用版 .zip:  $UNI_ZIP ($(lipo -archs "$UNI_STAGE_APP/Contents/MacOS/WinTab"))"
