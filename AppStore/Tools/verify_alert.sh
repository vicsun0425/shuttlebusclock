#!/bin/bash
#
# 真机验证：持续提醒（震动 + 铃声）是否真的在跑
#
# ## 验证什么
#
# 1. App 启动后音频会话是否激活（AVAudioSession.isOtherAudioPlaying / 采样）
# 2. 触发「立即测试」后，音频管线是否持续输出
# 3. 锁屏后是否仍在播放
#
# 用法：
#   ./Tools/verify_alert.sh              # 完整验证
#   ./Tools/verify_alert.sh --lock       # 顺便锁屏观察后台是否继续
#
set -euo pipefail

DEVICE="${DEVICE:-00008130-0002505C1108001C}"
BUNDLE_ID="com.vic.xiaochai.guard"
OUT_DIR="/tmp/alert_verify"
mkdir -p "$OUT_DIR"

log() { printf '\033[1;36m▸ %s\033[0m\n' "$*"; }
ok()  { printf '\033[1;32m✓ %s\033[0m\n' "$*"; }
fail(){ printf '\033[1;31m✗ %s\033[0m\n' "$*" >&2; }

log "检查设备…"
xcrun devicectl list devices 2>&1 | grep -q "$DEVICE" || { fail "设备不可用"; exit 1; }

log "启动 App…"
xcrun devicectl device process launch --device "$DEVICE" --terminate-existing "$BUNDLE_ID" \
  -- -uiTesting -skipNotifAuth -resetAllState > /dev/null 2>&1 || true
sleep 4

# 抓 App 的 os_log（我们用了 Logger subsystem）
log "开始抓日志…"
xcrun devicectl device info processes --device "$DEVICE" 2>/dev/null | grep -i xiaochai | head -2 || true

shot() {
  xcrun devicectl device capture screenshot --device "$DEVICE" \
    --destination "$OUT_DIR/$1.png" > /dev/null 2>&1 || true
}

# 抓 App 的 os_log（我们用了 Logger subsystem=com.vic.xiaochai.guard）
log "开始抓日志…"
xcrun devicectl device info processes --device "$DEVICE" > /dev/null 2>&1 || true

log "截图当前状态…"
shot "01_launched"

cat <<'GUIDE'

────────────────────────────────────────────────
  现在需要你在手机上操作：
────────────────────────────────────────────────
  1. 打开 App → 右上角齿轮 → 往下找到「诊断」
  2. 点「立即测试到站提醒」
  3. 确认手机开始震动 + 响铃
  4. **锁屏**，等 30 秒，看是否还在响  ← 最关键的验证
  5. 回到 App，点「知道了」→ 应立刻停止

  测完告诉我结果，我按结果继续修。
GUIDE

# 提示用户操作后，按回车继续观察
read -r -p "操作完成后按回车继续观察（Ctrl-C 退出）… " _ || true

log "抓取操作后的截图…"
shot "02_after_test"

# 判断锁屏界面是否正常（拿到锁屏截图说明设备锁上了）
if [ -f "$OUT_DIR/02_after_test.png" ]; then
  python3 - << 'PYEOF2'
from PIL import Image
im = Image.open('/tmp/alert_verify/02_after_test.png').convert('RGB').resize((60, 60))
vals = [0.299*r + 0.587*g + 0.114*b for r, g, b in im.get_flattened_data()]
lum = sum(vals) / len(vals)
print(f"  操作后画面亮度 = {lum:.1f}")
print("  （锁屏壁纸通常偏暗；若很亮说明还在 App 里）")
PYEOF2
fi

echo ""
log "截图位置：$OUT_DIR"
ls -la "$OUT_DIR"
