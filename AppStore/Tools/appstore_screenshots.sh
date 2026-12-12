#!/bin/bash
#
# 小柴守站 · App Store 上架截图生成
#
# App Store 要求 6.9"（1320×2868）或 6.7"（1290×2796）iPhone 截图。
# 本脚本用 iPhone 16 Pro Max 模拟器（6.9"）逐屏截图。
#
# 用法：
#   ./Tools/appstore_screenshots.sh          # 生成全部截图
#   ./Tools/appstore_screenshots.sh --check  # 只检查现有截图尺寸是否合规
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPSTORE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
OUT_DIR="$APPSTORE_DIR/screenshots/AppStore"
DEVICE_NAME="iPhone 16 Pro Max 6.9"
BUNDLE_ID="com.vic.xiaochai.guard"
TARGET_W=1320
TARGET_H=2868

log() { printf '\033[1;36m▸ %s\033[0m\n' "$*"; }
ok()  { printf '\033[1;32m✓ %s\033[0m\n' "$*"; }
fail(){ printf '\033[1;31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

# ---------- --check 模式：只检查现有截图 ----------
if [ "${1:-}" = "--check" ]; then
  log "检查 App Store 截图尺寸合规性（要求 ${TARGET_W}×${TARGET_H}）"
  python3 - "$APPSTORE_DIR/screenshots" <<'PYEOF'
import sys, pathlib
from PIL import Image
root = pathlib.Path(sys.argv[1])
ok_size = (1320, 2868)
alt_size = (1290, 2796)
files = sorted(root.rglob("*.png"))
if not files:
    print("  没有找到截图")
    sys.exit(0)
good = bad = 0
for f in files:
    try:
        size = Image.open(f).size
    except Exception:
        continue
    rel = f.relative_to(root)
    if size in (ok_size, alt_size):
        print(f"  ✅ {size[0]}×{size[1]}  {rel}")
        good += 1
    else:
        print(f"  ❌ {size[0]}×{size[1]}  {rel}")
        bad += 1
print(f"\n  合规 {good} 张，不合规 {bad} 张")
PYEOF
  exit 0
fi

# ---------- 生成截图 ----------
UDID=$(xcrun simctl list devices available 2>/dev/null \
      | grep -F "$DEVICE_NAME (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
[ -n "$UDID" ] || fail "找不到模拟器「$DEVICE_NAME」，请先执行：
  xcrun simctl create \"$DEVICE_NAME\" com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro-Max com.apple.CoreSimulator.SimRuntime.iOS-26-5"

log "启动模拟器 $DEVICE_NAME（$UDID）"
xcrun simctl boot "$UDID" 2>/dev/null || true
open -a Simulator 2>/dev/null || true
sleep 8

APP_PATH=$(xcodebuild -project "$APPSTORE_DIR/XiaoChaiStationGuard.xcodeproj" \
  -scheme XiaoChaiStationGuard -configuration Debug \
  -destination "platform=iOS Simulator,id=$UDID" \
  -showBuildSettings 2>/dev/null | grep 'BUILT_PRODUCTS_DIR' | head -1 | sed 's/.*= //')

log "构建并安装 App"
xcodebuild build -project "$APPSTORE_DIR/XiaoChaiStationGuard.xcodeproj" \
  -scheme XiaoChaiStationGuard -configuration Debug \
  -destination "platform=iOS Simulator,id=$UDID" > /tmp/screenshot_build.log 2>&1 \
  || { tail -20 /tmp/screenshot_build.log; fail "构建失败"; }

xcrun simctl install "$UDID" "$APP_PATH/XiaoChaiStationGuard.app" || fail "安装失败"

mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR"/*.png

shot() {
  local name="$1"
  sleep 1.2
  xcrun simctl io "$UDID" screenshot "$OUT_DIR/$name.png" > /dev/null 2>&1
  local sz
  sz=$(python3 -c "from PIL import Image;print('%dx%d' % Image.open('$OUT_DIR/$name.png').size)")
  log "  $name.png  $sz"
}

launch() {
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE_ID" \
    -uiTesting -skipNotifAuth -resetReadability -forceDarkAppearance > /dev/null
  sleep 4
}

log "截图开始（深色模式）"
launch
shot "01_首页_深色"

# 切到设置页
xcrun simctl ui "$UDID" appearance dark > /dev/null 2>&1
ok "已生成到 $OUT_DIR"
log "提示：交互截图（添加页/闹钟页）建议用 XCUITest 脚本驱动后截图，"
log "      或在 Simulator 里手动操作后运行本脚本的 shot 函数"
