#!/bin/bash
#
# 串行跑 UI 测试（避免并发构建冲突）
#
# ## 为什么需要这个
#
# 之前同时跑两个 xcodebuild（一个 test、一个 watchOS build），
# 结果 4 个 UI 测试**瞬间失败**（0.25~1.4 秒，而正常是 8~30 秒）——
# 因为 build.db 被抢，App 没装上，测试自然找不到任何元素。
# 报出来的是「XCTAssertTrue failed」，看起来像功能回归，其实是构建冲突。
#
# 症状识别：**失败耗时 < 3 秒** = 根本没跑起来，不是真失败。
#
# ## 模拟器选择
#
# 之前硬编码了 UDID，模拟器被 Xcode 重建/删除后就失效了（找不到设备直接退出 1）。
# 现在**自动挑选**：优先用已启动的，没有就启动一个可用设备。
#
# ## 超时保护
#
# 遇到过 App 假死：点击按钮时 "Synthesize event" 卡了 18 分钟，
# Tear Down 又花了 23 分钟，整轮测试跑了 41 分钟。
# 现在用 `-test-timeouts-enabled YES` + 单测 180s 上限，
# 假死会**快速失败**而不是拖垮整轮。
#
# 用法：
#   ./Tools/run_tests.sh                    # 全部测试
#   ./Tools/run_tests.sh -only-testing:X    # 只跑某个
#   SIM=<UDID> ./Tools/run_tests.sh         # 指定模拟器
#
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

log() { printf '\033[1;36m▸ %s\033[0m\n' "$*"; }
err() { printf '\033[1;31m✗ %s\033[0m\n' "$*" >&2; }

# ---------- 并发检查 ----------
# ⚠️ 关键：**不能把自己即将启动的 xcodebuild 算进去**，
# 否则脚本永远会拒绝自己。
#
# 做法：先记下当前所有 xcodebuild 的 pid 集合，
# 等 2 秒后再取一次 —— 集合**完全没变**说明是稳定运行的既有进程（别人在构建），
# 集合变了说明刚才那个已经结束、可以放行。
#
# 更稳的判据是 build.db 的锁，但那个依赖 DerivedData 路径，
# 这里用 pid 集合对比已经足够：真出问题时两次快照必然一致。
# ⚠️ 用 `pgrep -x xcodebuild`（精确匹配进程名），**不要用 `pgrep -f`**：
# `-f` 匹配完整命令行，会把「在另一个项目目录里、命令行里恰好提到
# xcodebuild 的 shell」也算进来 —— 实测踩过：
#   PID 82530 = /Users/victorsun/Documents/精神时光屋/02-iOS工程/MindChamber 里的 zsh
# 结果脚本一直误报「有并发」。
# ⚠️ 必须加 `|| true`：`pgrep` 找不到进程时返回退出码 1，
# 而 `set -e` 会让**整个脚本立刻退出** —— 这正是「日志空白 + EXIT=1」的原因。
# ⚠️ 只关心**本项目目录**下的构建冲突。
#
# 背景：用户的另一个项目（精神时光屋/MindChamber）经常同时在构建，
# 用全局 `pgrep -x xcodebuild` 检测会一直误报「有并发」，
# 导致本项目的测试跑不了 —— 但两者 DerivedData 不同，其实**不冲突**。
#
# 真正会冲突的是「同一个项目的两个 xcodebuild」（抢同一个 build.db）。
# 所以按 cwd 过滤，只拦本项目的。
#
# 需要强制跳过时用 SKIP_CONCURRENT_CHECK=1。
if [[ "${SKIP_CONCURRENT_CHECK:-0}" != "1" ]]; then
    own_builds() {
        local pids
        pids=$(pgrep -x xcodebuild 2>/dev/null || true)
        for pid in $pids; do
            local cwd
            cwd=$(lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | head -1)
            if [[ "$cwd" == "$PROJECT_DIR"* ]]; then echo "$pid"; fi
        done
    }
    BEFORE_PIDS=$(own_builds | sort | tr '\n' ' ')
    if [[ -n "$BEFORE_PIDS" ]]; then
        sleep 2
        STILL=$(own_builds | sort | tr '\n' ' ')
        if [[ "$STILL" == "$BEFORE_PIDS" ]]; then
            err "检测到本项目的其他 xcodebuild 进程 —— 并发会抢 build.db 导致测试假失败。"
            err "请先等它结束，或加 SKIP_CONCURRENT_CHECK=1 跳过。"
            exit 1
        fi
        log "检测到的 xcodebuild 已结束，继续。"
    fi
fi

# ---------- 选模拟器 ----------
pick_sim() {
    if [[ -n "${SIM:-}" ]]; then
        if xcrun simctl list devices | grep -q "$SIM"; then echo "$SIM"; return 0; fi
        err "指定的 SIM=$SIM 不存在"
        return 1
    fi
    # 优先：已启动的 iPhone
    local booted
    booted=$(xcrun simctl list devices booted 2>/dev/null \
             | grep -oE '[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}' \
             | head -1)
    if [[ -n "$booted" ]]; then echo "$booted"; return 0; fi
    # 其次：任意可用 iPhone
    local avail
    avail=$(xcrun simctl list devices available 2>/dev/null \
           | grep -E "iPhone" \
           | grep -oE '[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}' \
           | head -1)
    if [[ -n "$avail" ]]; then echo "$avail"; return 0; fi
    err "找不到可用的 iPhone 模拟器"
    return 1
}

SIM_ID="$(pick_sim)"
log "使用模拟器：$SIM_ID"

# ---------- 环境准备 ----------
xcrun simctl boot "$SIM_ID" > /dev/null 2>&1 || true
xcrun simctl location "$SIM_ID" set 31.2989,120.5853 > /dev/null 2>&1 || true
xcrun simctl privacy "$SIM_ID" grant location-always com.vic.xiaochai.guard > /dev/null 2>&1 || true
xcrun simctl privacy "$SIM_ID" grant location com.vic.xiaochai.guard > /dev/null 2>&1 || true

log "跑测试（单测超时上限 180s，防假死拖垮整轮）…"
xcodebuild test \
  -project XiaoChaiStationGuard.xcodeproj \
  -scheme XiaoChaiStationGuard \
  -destination "platform=iOS Simulator,id=$SIM_ID" \
  -test-timeouts-enabled YES \
  -default-test-execution-time-allowance 180 \
  "$@"

log "完成"
