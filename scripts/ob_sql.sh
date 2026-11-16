#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 交互式 obclient 会话（并发实验、截图用）。
# 用法: bash scripts/ob_sql.sh [test|sys] [其它 obclient 参数...]
#   test（默认）: root@test，库 tpch_2024212936
#   sys         : root@sys，库 oceanbase
# 等价于: docker exec -it oblab obclient -h127.0.0.1 -P2881 -uroot@test -p<密码> -D tpch_2024212936 -c -A
# mintty（Git Bash 默认窗口）下没有真正的 TTY，会自动加 winpty。
# ---------------------------------------------------------------------------
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_env.sh
source "$SCRIPT_DIR/_env.sh"

TENANT="${1:-test}"; [ $# -gt 0 ] && shift
if [ "$TENANT" = "sys" ]; then USER_AT="root@sys"; PWD_="$OB_SYS_PWD"; DB="oceanbase"
else USER_AT="root@${TENANT}"; PWD_="$OB_TEST_PWD"; DB="$OB_DB"; fi

PREFIX=()
if [ -t 0 ] && [ -t 1 ]; then TTY_FLAGS="-it"; else TTY_FLAGS="-i"; fi
if [ "${TERM_PROGRAM:-}" = "mintty" ] && command -v winpty >/dev/null 2>&1; then PREFIX=(winpty); TTY_FLAGS="-it"; fi

exec "${PREFIX[@]}" docker exec $TTY_FLAGS "$OB_CONTAINER" \
  obclient -h127.0.0.1 -P"$OB_PORT" -u"$USER_AT" $(pwd_arg "$PWD_") -D "$DB" -c -A "$@"
