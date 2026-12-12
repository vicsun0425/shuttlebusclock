#!/bin/bash
#
# 清理 UI 测试用的模拟器环境
#
# ## 为什么需要这个
#
# iOS 模拟器里有些系统 App 会在测试过程中**抢占前台**。
# 实测踩过的坑：Podcasts 自动恢复播客播放后跑到前台，
# 于是 `app.screenshot()` 截到的是**播客界面**而不是我们的 App ——
# 表现为一连串莫名其妙的断言失败：
#
#   - test_11「深色模式亮度过高 237」（实际截到浅色的 Podcasts 界面）
#   - test_08「主视觉变成静态图」（实际截到播客列表页）
#   - test_09/10「Failed to compute hit point ... {{inf, inf}}」
#     （元素 frame 无效，说明 App 根本没在前台）
#
# 排查信号：截图左上角出现「◀ <App 名>」返回按钮 = 截到的是别的 App。
#
# ## 用法
#
#   ./Tools/clean_simulator.sh              # 清理默认模拟器
#   ./Tools/clean_simulator.sh <UDID>       # 清理指定模拟器
#
set -euo pipefail

# 默认用 iOS 26.5 的 iPhone 16 Pro Max：
# iOS 26.2 模拟器上有 SwiftUI 表单布局 bug（TextField 被压扁到 7pt 高，
# 导致所有涉及输入的 UI 测试必挂），26.5 上正常。
SIM_ID="${1:-0ECB08BC-EA4F-4C68-BD75-9A152775BDF1}"
BUNDLE_ID="com.vic.xiaochai.guard"

log() { printf '\033[1;36m▸ %s\033[0m\n' "$*"; }
ok()  { printf '\033[1;32m✓ %s\033[0m\n' "$*"; }

log "清理模拟器 $SIM_ID"

# 1) 卸载会抢占前台的 App（按实际踩坑记录）
for b in com.apple.podcasts com.apple.mobilesafari com.apple.Preferences \
         com.apple.Maps com.apple.Music com.apple.mail com.apple.reminders; do
  if xcrun simctl uninstall "$SIM_ID" "$b" 2>/dev/null; then
    ok "已卸载 $b"
  fi
done

# 2) 结束所有其他 App 进程
for b in com.apple.podcasts com.apple.mobilesafari com.apple.Preferences \
         com.apple.Maps com.apple.Music com.apple.mail com.apple.reminders; do
  xcrun simctl terminate "$SIM_ID" "$b" 2>/dev/null || true
done

# 3) 重置模拟器前台栈（关机重启最彻底）
log "重启模拟器以清空前台栈…"
xcrun simctl shutdown "$SIM_ID" 2>/dev/null || true
sleep 3
xcrun simctl boot "$SIM_ID" 2>/dev/null || true
sleep 10
ok "模拟器已重启"

# 给 App 授权定位
#
# ⚠️ 必须做：`simctl erase` 或重置模拟器后，定位权限会变成「拒绝」，
# 于是 `startUpdatingLocation()` 不会下发坐标 →
# 诊断面板「实时位置」永远显示「尚未拿到定位 ❌」，
# 依赖定位的 UI 测试全部失败。
log "授权定位权限…"
xcrun simctl privacy "$SIM_ID" grant location-always com.vic.xiaochai.guard 2>/dev/null || true
xcrun simctl privacy "$SIM_ID" grant location com.vic.xiaochai.guard 2>/dev/null || true

# 设置模拟位置（苏州），让定位链路有数据源
xcrun simctl location "$SIM_ID" set 31.2989,120.5853 2>/dev/null || true
ok "已授权定位并设置模拟位置"


# 4) 装上最新的 App
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPSTORE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_PATH="$APPSTORE_DIR/build/device/XiaoChaiStationGuard.app"
if [ -d "$APP_PATH" ]; then
  xcrun simctl install "$SIM_ID" "$APP_PATH" && ok "已安装最新构建"
else
  log "（跳过安装：$APP_PATH 不存在）"
fi

# 5) 校验：启动我们的 App 并确认在前台
xcrun simctl launch "$SIM_ID" "$BUNDLE_ID" \
  -uiTesting -skipNotifAuth -resetReadability -forceDarkAppearance > /dev/null 2>&1
sleep 5
xcrun simctl io "$SIM_ID" screenshot /tmp/_clean_check.png > /dev/null 2>&1

python3 - << 'PYEOF'
from PIL import Image
im = Image.open('/tmp/_clean_check.png').convert('RGB').resize((80, 80))
vals = [0.299*r + 0.587*g + 0.114*b for r, g, b in im.get_flattened_data()]
lum = sum(vals) / len(vals)
print(f"  首页平均亮度 = {lum:.1f}")
if lum < 120:
    print("  ✓ 深色模式正常，前台是我们的 App")
elif lum > 200:
    print("  ⚠ 界面偏亮 —— 可能不是深色模式，或前台被别的 App 抢占了")
else:
    print("  · 浅色模式")
PYEOF

ok "清理完成"
