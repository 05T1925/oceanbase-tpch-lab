#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 6 章（P8）容器内 shell 命令留证：把命令与输出写进 logs/exp06/sh_<name>.log
#
# 用法: bash sql/exp06/sh_run.sh [-n] <name> <step> '<容器内 sh -c 命令>'
#   -n      新建（覆盖）日志；默认追加
#   name    日志名：logs/exp06/sh_<name>.log
#   step    步骤标签（写进分段头，方便 grep）
# 分段头同时记录宿主北京时间与容器时间（容器 date = UTC，日志时间戳也是 UTC），
# 然后写出原样命令 "$ docker exec oblab sh -c '…'"，最后写退出码。
# 只读查看：本脚本不做任何限制，调用方自己保证命令只读（ls / du / grep / stat / wc）。
# ---------------------------------------------------------------------------
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../scripts/_env.sh
source "$SCRIPT_DIR/../../scripts/_env.sh"

NEW=0
if [ "${1:-}" = "-n" ]; then NEW=1; shift; fi
[ $# -eq 3 ] || { echo "用法: bash sql/exp06/sh_run.sh [-n] <name> <step> '<cmd>'" >&2; exit 2; }
NAME="$1"; STEP="$2"; CMD="$3"
LOG="$LAB_ROOT/logs/exp06/sh_${NAME}.log"
mkdir -p "$(dirname "$LOG")"

CUTC="$(docker exec "$OB_CONTAINER" date -u '+%F %T')"
HDR="-- sh_run | host=$(date '+%F %T %z') | container_utc=${CUTC} | step=${STEP}"
if [ "$NEW" -eq 1 ]; then : > "$LOG"; else printf '\n' >> "$LOG"; fi
{ printf '%s\n' "$HDR"; printf "\$ docker exec %s sh -c '%s'\n" "$OB_CONTAINER" "$CMD"; } | tee -a "$LOG"
docker exec "$OB_CONTAINER" sh -c "$CMD" 2>&1 | tee -a "$LOG"
RC=${PIPESTATUS[0]}
printf -- '-- exit=%s\n' "$RC" | tee -a "$LOG"
exit "$RC"
