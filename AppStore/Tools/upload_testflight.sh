#!/bin/bash
#
# 小柴守站 · TestFlight 上传脚本
#
# 流程：递增 Build 号 → Archive → 导出 IPA → 校验 → 上传到 App Store Connect
#
# 用法：
#   ./Tools/upload_testflight.sh              # 完整流程（含上传）
#   ./Tools/upload_testflight.sh --build-only # 只打包导出 IPA，不上传
#   ./Tools/upload_testflight.sh --no-bump   # 不递增 Build 号
#
# 前置条件（只做过一次）：
#   1. Xcode → Settings → Accounts 里登录有 App Store Connect 权限的账号
#   2. App Store Connect → 我的 App 里创建好 App，Bundle ID 与本工程一致
#   3. App Store Connect 里的「协议/税务/银行」全部已接受（否则导出时报
#      "App Store Connect access for xxx is required"）
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPSTORE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT="$APPSTORE_DIR/XiaoChaiStationGuard.xcodeproj"
SCHEME="XiaoChaiStationGuard"
TEAM_ID="C4QUN943Q9"
EXPORT_PLIST="$SCRIPT_DIR/ExportOptions.plist"

ARCHIVE_DIR="${ARCHIVE_DIR:-$APPSTORE_DIR/build/archive}"
IPA_DIR="${IPA_DIR:-$APPSTORE_DIR/build/ipa}"
LOG_DIR="$APPSTORE_DIR/build/logs"

UPLOAD_ONLY=0
BUMP_BUILD=1
for arg in "$@"; do
  case "$arg" in
    --build-only) UPLOAD_ONLY=1 ;;
    --no-bump)   BUMP_BUILD=0 ;;
    *) echo "未知参数：$arg"; exit 1 ;;
  esac
done

mkdir -p "$LOG_DIR"

log()  { printf '\033[1;36m▸ %s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m✓ %s\033[0m\n' "$*"; }
fail() { printf '\033[1;31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

# ---------- 1. 递增 Build 号 ----------
# 注意：不用 `grep | head | awk` 管道——pipefail 下 head 提前退出会让 grep 收到
# SIGPIPE，整个管道返回非零，配合 set -e 会直接把脚本干掉。
read_yaml_value() {
  local key="$1"
  # 用 sed 的 q 指令提前退出，不产生 SIGPIPE（pipefail 下 grep|head 会出问题）
  sed -nE "s/^[[:space:]]*${key}:[[:space:]]*([^[:space:]#]+).*/\1/p; T; q" \
    "$APPSTORE_DIR/project.yml"
}

CURRENT_BUILD=$(read_yaml_value CURRENT_PROJECT_VERSION)
CURRENT_VERSION=$(read_yaml_value MARKETING_VERSION)
[ -n "$CURRENT_BUILD" ] || fail "无法从 project.yml 读取 CURRENT_PROJECT_VERSION"
[ -n "$CURRENT_VERSION" ] || fail "无法从 project.yml 读取 MARKETING_VERSION"
NEXT_BUILD=$((CURRENT_BUILD + 1))

if [ "$BUMP_BUILD" -eq 1 ]; then
  log "递增 Build 号：${CURRENT_BUILD} → ${NEXT_BUILD}（Version 保持 ${CURRENT_VERSION}）"
  # 不用 sed -i ''：BSD sed 的空后缀参数在部分环境下会被当成文件名。
  # 用 Python 做精确替换（保留缩进与行尾注释），跨环境更稳。
  if ! python3 - "$APPSTORE_DIR/project.yml" "$NEXT_BUILD" <<'PYEOF'
import re, sys, pathlib
path = pathlib.Path(sys.argv[1])
new_build = sys.argv[2]
text = path.read_text(encoding="utf-8")
# 只替换 CURRENT_PROJECT_VERSION: 后的数字，保留缩进与行尾注释
pattern = re.compile(r'^([ \t]*CURRENT_PROJECT_VERSION:[ \t]*)(\d+)(.*)$',
                     re.MULTILINE)
if not pattern.search(text):
    sys.exit("找不到 CURRENT_PROJECT_VERSION")
text = pattern.sub(lambda m: f"{m.group(1)}{new_build}{m.group(3)}", text, count=1)
path.write_text(text, encoding="utf-8")
PYEOF
  then
    fail "Build 号更新失败"
  fi
  # 回读确认
  VERIFY=$(read_yaml_value CURRENT_PROJECT_VERSION)
  [ "$VERIFY" = "$NEXT_BUILD" ] || fail "Build 号更新失败：期望 $NEXT_BUILD，实际 $VERIFY"
  ok "project.yml 已更新为 Build $NEXT_BUILD"
else
  NEXT_BUILD="$CURRENT_BUILD"
  log "跳过 Build 号递增（保持 ${NEXT_BUILD}）"
fi

# ---------- 2. 生成工程 ----------
log "生成 Xcode 工程（xcodegen）"
(cd "$APPSTORE_DIR" && xcodegen generate) > "$LOG_DIR/xcodegen.log" 2>&1 \
  || { cat "$LOG_DIR/xcodegen.log"; fail "xcodegen 失败"; }
ok "工程已生成"

# ---------- 3. Archive ----------
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
ARCHIVE_PATH="$ARCHIVE_DIR/XiaoChaiStationGuard-$TIMESTAMP.xcarchive"
mkdir -p "$ARCHIVE_DIR"

log "Archive（Release / generic/platform=iOS）… 这一步约 1-3 分钟"
(cd "$APPSTORE_DIR" && xcodebuild archive \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE_PATH" \
  | tee "$LOG_DIR/archive-$TIMESTAMP.log" | grep -E "error:|warning: .*Sign|ARCHIVE" || true)

[ -d "$ARCHIVE_PATH" ] || { fail "Archive 未生成产物，见 $LOG_DIR/archive-$TIMESTAMP.log"; }
ok "Archive 完成：$ARCHIVE_PATH"

# ---------- 4. 导出 IPA ----------
rm -rf "$IPA_DIR" && mkdir -p "$IPA_DIR"
log "导出 IPA（method = app-store-connect）…"

EXPORT_LOG="$LOG_DIR/export-$TIMESTAMP.log"
set +e
(cd "$APPSTORE_DIR" && xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportOptionsPlist "$EXPORT_PLIST" \
  -exportPath "$IPA_DIR") > "$EXPORT_LOG" 2>&1
EXPORT_EXIT=$?
set -e

if [ $EXPORT_EXIT -ne 0 ]; then
  echo ""
  echo "────────── 导出失败（常见原因）──────────"
  grep -iE "error" "$EXPORT_LOG" | head -10
  cat <<'GUIDE'

① "No profiles for 'com.vic.xiaochai.guard' were found"
   → **App Store Connect 里还没创建这个 App**，Xcode 拿不到 App Store 分发描述文件。
     去 https://appstoreconnect.apple.com → 我的 App → + → 新建 App：
       名称：小柴守站
       主要语言：简体中文
       Bundle ID：com.vic.xiaochai.guard   ← 必须完全一致
       SKU：xiaochai-001
     建好后回 Xcode → Settings → Accounts → Download Manual Profiles，
     再重跑本脚本。
     （本工程的 Widget / Watch 扩展也要各自建 App ID：
      com.vic.xiaochai.guard.widget / .watch）

② "App Store Connect access for <TEAM> is required"
   → 账号没有 App Store Connect 权限。去 App Store Connect → 右上角「协议、税务、银行」
     接受所有协议；再回 Xcode → Settings → Accounts 删掉该账号重新登录，
     登录时选「App Store Connect」而非仅「Apple Developer」。

③ "No signing certificate" / "requires a provisioning profile"
   → Xcode → Target → Signing & Capabilities → 勾 Automatically manage signing，
     Team 选 C4QUN943Q9；Xcode 会自动创建 Apple Distribution 证书。
     前提是 ①② 已完成（证书要靠 ASC 账号去创建）。

④ "Unable to authenticate" / 一直要密码
   → App Store Connect 的 App 专用密码没生成：
     appleid.apple.com → 登录 → 安全 → 生成 App 专用密码（用于 Transporter/上传）。

⑤ "redistribution" / 描述文件不匹配
   → Bundle ID 与 App Store Connect 里创建的不一致，或该 App 尚未创建。
GUIDE
  exit $EXPORT_EXIT
fi

IPA_FILE=$(find "$IPA_DIR" -name "*.ipa" | head -1)
[ -n "$IPA_FILE" ] || { fail "未找到导出的 IPA，见 $EXPORT_LOG"; }
ok "IPA 已导出：$IPA_FILE"

# ---------- 5. 校验 IPA 签名 ----------
log "校验 IPA 签名与描述文件…"
TMP_EXTRACT=$(mktemp -d)
unzip -q "$IPA_FILE" -d "$TMP_EXTRACT" 2>/dev/null || true
APP_IN_IPA=$(find "$TMP_EXTRACT/Payload" -maxdepth 1 -name "*.app" | head -1)
if [ -n "$APP_IN_IPA" ]; then
  SIGN_AUTH=$(codesign -dvv "$APP_IN_IPA" 2>&1 | grep "Authority=" | tail -1)
  echo "   签名：$SIGN_AUTH"
  if echo "$SIGN_AUTH" | grep -q "Apple Distribution"; then
    ok "签名正确（Apple Distribution）"
  else
    fail "签名不是 Apple Distribution，当前是：$SIGN_AUTH"
  fi
  if [ -f "$APP_IN_IPA/embedded.mobileprovision" ]; then
    PROFILE_NAME=$(security cms -D -i "$APP_IN_IPA/embedded.mobileprovision" 2>/dev/null \
      | plutil -extract Name raw - 2>/dev/null || echo "?")
    echo "   描述文件：$PROFILE_NAME"
    if echo "$PROFILE_NAME" | grep -qi "App Store"; then
      ok "描述文件正确（App Store 分发）"
    else
      fail "描述文件不是 App Store 分发：$PROFILE_NAME"
    fi
  fi
fi
rm -rf "$TMP_EXTRACT"

# ---------- 6. 上传 ----------
if [ "$UPLOAD_ONLY" -eq 1 ]; then
  ok "仅打包完成（--build-only），IPA 在：$IPA_FILE"
  exit 0
fi

log "上传到 App Store Connect…"
UPLOAD_LOG="$LOG_DIR/upload-$TIMESTAMP.log"
set +e
xcrun altool --upload-app "$IPA_FILE" --type ios > "$UPLOAD_LOG" 2>&1
UPLOAD_EXIT=$?
set -e

if [ $UPLOAD_EXIT -ne 0 ]; then
  echo ""
  grep -iE "error|ERROR" "$UPLOAD_LOG" | head -10
  cat <<'GUIDE'

上传常见原因：
① altool 会弹出系统对话框要求输入「App 专用密码」（不是 Apple ID 密码）。
   生成方式：appleid.apple.com → 登录 → 安全 → 生成 App 专用密码。
   如果没弹窗而是直接报错，说明命令行无法交互，请改用 Xcode Organizer 上传。

② 更推荐的做法（无需任何额外凭据）：
   Xcode → 打开 Organizer（Product → Archive）→ 选中刚构建的 Archive →
   Distribute App → App Store Connect → Upload → 勾选 "Manage Version and Build Number"
   选否（版本号由脚本控制）→ 上传。

③ App Store Connect 里的「协议、税务、银行」未接受 → 会被拒绝并提示具体条款。
GUIDE
  exit $UPLOAD_EXIT
fi

ok "上传成功！"
echo ""
echo "下一步："
echo "  1. 打开 https://appstoreconnect.apple.com → 我的 App → 小柴守站 → TestFlight"
echo "  2. 等构建处理完成（5-15 分钟）"
echo "  3. 内部测试 → 添加测试者（最多 100 人，无需审核）"
echo "  4. 外测需要 Beta 审核；发朋友圈用公开链接 testflight.apple.com/join/xxx"
echo ""
echo "  Build 号：$NEXT_BUILD    日志：$LOG_DIR"
