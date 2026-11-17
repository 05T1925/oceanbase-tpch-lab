#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 3 章计时组专用运行器（与 scripts/run_sql.sh 同样的 obclient 参数：-c -vvv -t --unbuffered）
#   - 同一个 obclient 会话执行整份 timing/*.sql
#   - 被测语句（回显中带 /* Tnn-X rK */ 标记）的结果表格行不写日志（Q2 有约 50 万行），
#     只保留语句回显与 "N rows in set (x sec)"；其余语句（如末尾的 GV$OB_SQL_AUDIT 查询）原样保留
#   - 日志头记录：时间、宿主空闲内存（Git Bash 的 /proc/meminfo，即 Windows 空闲物理内存）、docker stats 一行
# 用法: bash sql/exp03/timing/run_timing.sh sql/exp03/timing/t02_distinct.sql
# 日志: logs/exp03/timing/<同名>.log
# ---------------------------------------------------------------------------
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../scripts/_env.sh
source "$HERE/../../../scripts/_env.sh"

SQL_FILE="${1:?用法: run_timing.sh <timing sql>}"
[ -f "$SQL_FILE" ] || { echo "不存在: $SQL_FILE" >&2; exit 2; }
if grep -qU $'\r' "$SQL_FILE"; then echo "SQL 文件含 CRLF: $SQL_FILE" >&2; exit 2; fi
LOG="$LAB_ROOT/logs/exp03/timing/$(basename "${SQL_FILE%.sql}").log"
mkdir -p "$(dirname "$LOG")"

T0=$(date +%s)
{
  echo "-- run_timing.sh | start=$(date '+%F %T %z') | sql=${SQL_FILE#"$LAB_ROOT"/}"
  echo "-- host_mem | $(grep -E '^(MemTotal|MemFree)' /proc/meminfo | tr -s ' ' | tr '\n' ' ')"
  echo "-- docker_stats | $(docker stats --no-stream --format '{{.Name}} cpu={{.CPUPerc}} mem={{.MemUsage}} ({{.MemPerc}})' "$OB_CONTAINER")"
  echo "-- 被测语句的结果行已过滤，仅保留回显与 rows in set (x sec)"
} | tee "$LOG"

docker exec -i "$OB_CONTAINER" obclient -h127.0.0.1 -P"$OB_PORT" -u"root@${OB_TENANT}" $(pwd_arg "$OB_TEST_PWD") \
    -D "$OB_DB" -c -vvv -t --unbuffered --default-character-set=utf8mb4 < "$SQL_FILE" 2>&1 \
  | awk '
      /\/\* T[0-9]+-[A-Z] r[0-9]+ / { drop = 1 }
      drop && /^[|+]/ { next }
      /rows? in set|^Empty set/ { drop = 0 }
      { print }' \
  | tee -a "$LOG" | grep -E 'rows? in set|^Empty set|ERROR' | tail -3
RC=${PIPESTATUS[0]}

{
  echo "-- docker_stats_end | $(docker stats --no-stream --format '{{.Name}} cpu={{.CPUPerc}} mem={{.MemUsage}} ({{.MemPerc}})' "$OB_CONTAINER")"
  echo "-- run_timing.sh | end=$(date '+%F %T %z') | exit=$RC | wall=$(( $(date +%s) - T0 ))s | log=${LOG#"$LAB_ROOT"/}"
} | tee -a "$LOG"
exit "$RC"
