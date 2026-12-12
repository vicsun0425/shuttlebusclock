#!/bin/bash
#
# 真机验证：Live Activity（锁屏卡片 + 灵动岛）
#
# ## 为什么必须手动锁屏
#
# Live Activity 渲染在**系统层**（锁屏界面 / 灵动岛），不在 App 里。
# - App 在**前台**时 Live Activity **不显示**（iOS 设计如此）
# - XCUITest 只能截 App 自己的窗口，**截不到锁屏和灵动岛**
#   （实测：切到 SpringBoard 后，模拟器的锁屏按钮不暴露给 XCUITest，
#     试过「电源键 / Sleep / Lock Screen / 睡眠 / ロック」全部找不到，
#     `XCUIDevice.shared.press(.home)` 只能回主屏，锁不了）
# - `devicectl` 和 `simctl` 都**没有锁屏命令**
#
# 所以：脚本负责「启动 Activity → 等你锁屏 → 自动抓图 → 抓日志」，
# 锁屏那一下必须你手动按电源键。
#
# ## 用法
#
#   ./Tools/verify_liveactivity.sh
#
set -euo pipefail

DEVICE="${DEVICE:-00008130-0002505C1108001C}"
BUNDLE_ID="com.vic.xiaochai.guard"
OUT_DIR="/tmp/liveactivity_verify"
rm -rf "$OUT_DIR"; mkdir -p "$OUT_DIR"

log()  { printf '\033[1;36m▸ %s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m✓ %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m! %s\033[0m\n' "$*"; }

log "检查设备…"
xcrun devicectl list devices 2>&1 | grep -q "$DEVICE" || {
  echo "设备不可用（手机是否连上了？）" >&2; exit 1; }

shot() {
  xcrun devicectl device capture screenshot --device "$DEVICE" \
    --destination "$OUT_DIR/$1.png" > /dev/null 2>&1 || true
  if [ -f "$OUT_DIR/$1.png" ]; then ok "已截图 $1.png"; else warn "截图失败 $1"; fi
}

# 竖屏归一（手机横过来时截图会旋转）
normalize() {
  python3 - "$1" "$2" << 'PYEOF' 2>/dev/null || true
import sys
from PIL import Image
src, dst = sys.argv[1], sys.argv[2]
im = Image.open(src)
if im.size[0] > im.size[1]:
    im = im.rotate(-90, expand=True)
im.save(dst)
PYEOF
}

log "启动 App 并拉起 Live Activity（5km / 守护中）…"
xcrun devicectl device process launch --device "$DEVICE" --terminate-existing \
  "$BUNDLE_ID" -- -uiTesting -skipNotifAuth -resetAllState \
  -showLiveActivity 5.0 2>&1 | grep -E "Launched|ERROR" || true

sleep 3
log "抓 App 前景状态（此时不该有 Live Activity —— 这是正常的）…"
shot "01_app_foreground"
normalize "$OUT_DIR/01_app_foreground.png" "$OUT_DIR/01_app_foreground_n.png" 2>/dev/null || true

cat <<'GUIDE'

────────────────────────────────────────────────────────────
  请你手动操作（按顺序）：
────────────────────────────────────────────────────────────
  ① **按电源键锁屏**，等 2~3 秒
     → 看锁屏界面：顶部/左下角应该出现「小柴守站」的距离卡片
       显示「5.0 km」+「守护中」阶段 + 柴犬图

  ② 看到后回终端按回车，我抓锁屏截图

  ③ 再解锁回到主屏，**长按灵动岛区域**
     → 展开态应该显示：目的地 + 距离 + 阶段
     （iPhone 14 Pro 及以上才有灵动岛；没有就跳过这步）

  ④ 展开后回终端按回车，我抓灵动岛截图

GUIDE

read -r -p "锁屏完成后按回车（Ctrl-C 退出）… " _ || true

log "抓取锁屏状态…"
shot "02_lockscreen"
normalize "$OUT_DIR/02_lockscreen.png" "$OUT_DIR/02_lockscreen_n.png" 2>/dev/null || true

cat <<'GUIDE2'

────────────────────────────────────────────────────────────
  现在：解锁回到主屏 → **长按灵动岛** → 看到展开的 Live Activity
────────────────────────────────────────────────────────────
  没有灵动岛的机型，直接按回车跳过。

GUIDE2

read -r -p "灵动岛展开后按回车（Ctrl-C 退出）… " _ || true

log "抓取灵动岛状态…"
shot "03_dynamic_island"
normalize "$OUT_DIR/03_dynamic_island.png" "$OUT_DIR/03_dynamic_island_n.png" 2>/dev/null || true

echo ""
log "结果都在：$OUT_DIR"
ls -la "$OUT_DIR"

cat <<'EOF'

────────────────────────────────────────────────────────────
  怎么判读
────────────────────────────────────────────────────────────
  02_lockscreen_n.png    → 锁屏卡片
      应看到：目的地名 / 「5.0 km」/「守护中」/ 柴犬图

  03_dynamic_island_n.png → 灵动岛
      紧凑态：两侧小图标 + 距离数字
      展开态：完整卡片

  如果锁屏上什么都没有：
    · 检查诊断面板「实时活动」那一行 —— 它显示的是**系统实际存在的
      Activity 数量**（问系统，不是问自己），显示「运行中（5.0 km）」
      才说明 Activity 真的注册上了
    · 还要确认手机 设置 → 通用 → 实时活动 里没有关掉我们
EOF
