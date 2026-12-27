#!/usr/bin/env bash
# WinTab 双架构打包脚本：产出 dist/WinTab.app（ARM64 专用）与 dist/WinTab-Universal.app（通用 + .zip）
# 用法：./scripts/package_dual.sh [--build]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

SRC_APP="$ROOT_DIR/DerivedData/Build/Products/Release/WinTab.app"
DIST_DIR="$ROOT_DIR/dist"
ARM_APP="$DIST_DIR/WinTab.app"
UNI_APP="$DIST_DIR/WinTab-Universal.app"

DO_BUILD=0
for arg in "$@"; do
  case "$arg" in
    --build) DO_BUILD=1 ;;
    *) echo "用法: $0 [--build]" >&2; exit 1 ;;
  esac
done

if [ "$DO_BUILD" = "1" ] || [ ! -d "$SRC_APP" ]; then
  echo "==> 编译 Release (Universal)..."
  xcodebuild -project WinTab.xcodeproj -scheme Release -configuration Release -derivedDataPath DerivedData
fi

[ -d "$SRC_APP" ] || { echo "错误：未找到 $SRC_APP" >&2; exit 1; }

mkdir -p "$DIST_DIR"

echo "==> 复制通用双架构包 → $(basename "$UNI_APP")..."
rm -rf "$UNI_APP"
ditto "$SRC_APP" "$UNI_APP"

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
print(f"  WinTab.app 已瘦身 {thinned} 个通用二进制，释放 {saved / 1024 / 1024:.1f} MB")
PYEOF

if [ -x "$HOME/.config/codesigning/sign-local.sh" ]; then
  echo "==> 固定本地证书签名..."
  "$HOME/.config/codesigning/sign-local.sh" "$ARM_APP"
  "$HOME/.config/codesigning/sign-local.sh" "$UNI_APP"
else
  echo "==> 提示：未找到 $HOME/.config/codesigning/sign-local.sh，仅对瘦身后的 WinTab.app 做临时 ad-hoc 签名"
  codesign --force --deep --sign - "$ARM_APP"
fi

echo "==> 打包分发压缩包 $(basename "${UNI_APP}.zip")..."
rm -f "${UNI_APP}.zip"
ditto -c -k --sequesterRsrc --keepParent "$UNI_APP" "${UNI_APP}.zip"

echo "==> 完成："
echo "  ARM64: $ARM_APP ($(lipo -archs "$ARM_APP/Contents/MacOS/WinTab"))"
echo "  通用版: $UNI_APP ($(lipo -archs "$UNI_APP/Contents/MacOS/WinTab")) + .zip"
