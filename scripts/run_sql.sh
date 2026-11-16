#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 运行一个 SQL 文件并把原始输出写入 logs/（同时回显到终端）。
#
# 用法: bash scripts/run_sql.sh [选项] <sql文件>
#   -t <tenant>  租户，默认 test；为 sys 时默认用户 root@sys、库 oceanbase、密码取 sys 密码
#   -u <user>    用户名（不带 @租户），默认 root
#   -p <pwd>     密码，默认按租户取 scripts/_env.sh
#   -D <db>      数据库，默认 tpch_2024212936（sys 默认 oceanbase）；传 - 表示不指定库
#   -S           经容器内本地 socket 连接（secure_file_priv 只能这样改）
#   -f           出错继续执行（obclient --force），用于"预期会报错"的演示 SQL
#                注意：-f 模式下即使有语句报错，obclient 退出码仍为 0 —— 以日志里的 ERROR 行为准
#   -o <log>     指定日志文件路径（相对仓库根或绝对路径）
#   -a           追加写日志（默认覆盖）
#
# 日志映射: sql/expNN/x.sql -> logs/expNN/x.log；其它位置的文件 -> logs/misc/x.log
# 退出码 = obclient 的退出码（CRLF 文件、参数错误等前置检查失败返回 2）
# obclient 参数: -c 保留注释/Hint，-vvv 回显语句与耗时，-t 表格输出（见 _通用约定 C 节）
# ---------------------------------------------------------------------------
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_env.sh
source "$SCRIPT_DIR/_env.sh"

TENANT="$OB_TENANT"; USER_NAME="root"; PWD_ARG=""; DB_ARG=""; USE_SOCK=0; FORCE=0; LOG_ARG=""; APPEND=0
while getopts ":t:u:p:D:Sfo:a" opt; do
  case "$opt" in
    t) TENANT="$OPTARG" ;;
    u) USER_NAME="$OPTARG" ;;
    p) PWD_ARG="$OPTARG" ;;
    D) DB_ARG="$OPTARG" ;;
    S) USE_SOCK=1 ;;
    f) FORCE=1 ;;
    o) LOG_ARG="$OPTARG" ;;
    a) APPEND=1 ;;
    *) echo "用法: bash scripts/run_sql.sh [-t tenant] [-u user] [-p pwd] [-D db|-] [-S] [-f] [-o log] [-a] <sql文件>" >&2; exit 2 ;;
  esac
done
shift $((OPTIND - 1))
[ $# -eq 1 ] || { echo "需要且只需要一个 SQL 文件参数" >&2; exit 2; }
SQL_FILE="$1"
[ -f "$SQL_FILE" ] || { echo "SQL 文件不存在: $SQL_FILE" >&2; exit 2; }

# CRLF 防线：Git Bash 的 grep 默认文本模式会吞掉 \r，必须 -U
if grep -qU $'\r' "$SQL_FILE"; then
  echo "SQL 文件含 CRLF（\\r），会干扰 DELIMITER，请先转成 LF: $SQL_FILE" >&2; exit 2
fi

# 租户相关默认值
if [ "$TENANT" = "sys" ]; then
  : "${PWD_ARG:=$OB_SYS_PWD}"; [ -n "$DB_ARG" ] || DB_ARG="oceanbase"
else
  : "${PWD_ARG:=$OB_TEST_PWD}"; [ -n "$DB_ARG" ] || DB_ARG="$OB_DB"
fi
[ "$DB_ARG" = "-" ] && DB_ARG=""

# 计算相对仓库根的路径与日志路径
SQL_ABS="$(cd "$(dirname "$SQL_FILE")" && pwd)/$(basename "$SQL_FILE")"
SQL_REL="${SQL_ABS#"$LAB_ROOT"/}"
if [ -n "$LOG_ARG" ]; then
  case "$LOG_ARG" in /*|[A-Za-z]:*) LOG_FILE="$LOG_ARG" ;; *) LOG_FILE="$LAB_ROOT/$LOG_ARG" ;; esac
elif [[ "$SQL_REL" == sql/* ]]; then
  LOG_FILE="$LAB_ROOT/logs/${SQL_REL#sql/}"; LOG_FILE="${LOG_FILE%.sql}.log"
else
  LOG_FILE="$LAB_ROOT/logs/misc/$(basename "${SQL_FILE%.sql}").log"
fi
mkdir -p "$(dirname "$LOG_FILE")"
LOG_REL="${LOG_FILE#"$LAB_ROOT"/}"

if [ "$USE_SOCK" -eq 1 ]; then CONN=(-S "$OB_SOCK"); else CONN=(-h127.0.0.1 -P"$OB_PORT"); fi
# --unbuffered：每条语句后刷新 stdout，否则经管道时 stdout 全缓冲、stderr 不缓冲，ERROR 行会跑到日志开头
OPTS=(-c -vvv -t --unbuffered --default-character-set=utf8mb4)
[ "$FORCE" -eq 1 ] && OPTS+=(--force)
[ -n "$DB_ARG" ] && OPTS+=(-D "$DB_ARG")

T0=$(date +%s)
HEADER="-- run_sql.sh | start=$(date '+%F %T %z') | sql=$SQL_REL | tenant=$TENANT user=$USER_NAME db=${DB_ARG:-(none)} conn=$([ "$USE_SOCK" -eq 1 ] && echo socket || echo tcp:$OB_PORT) force=$FORCE"
if [ "$APPEND" -eq 1 ]; then printf '\n%s\n' "$HEADER" | tee -a "$LOG_FILE"; else printf '%s\n' "$HEADER" | tee "$LOG_FILE"; fi

docker exec -i "$OB_CONTAINER" obclient "${CONN[@]}" -u"${USER_NAME}@${TENANT}" $(pwd_arg "$PWD_ARG") "${OPTS[@]}" \
  < "$SQL_FILE" 2>&1 | tee -a "$LOG_FILE"
RC=${PIPESTATUS[0]}

printf -- '-- run_sql.sh | end=%s | exit=%s | wall=%ss | log=%s\n' "$(date '+%F %T %z')" "$RC" "$(( $(date +%s) - T0 ))" "$LOG_REL" | tee -a "$LOG_FILE"
exit "$RC"
