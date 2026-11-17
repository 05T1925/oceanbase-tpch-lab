#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 8 章计时组运行器（复制自 sql/exp07/timing/run_timing.sh；改动：目录改为 exp08，已有日志不覆盖而改名为 *.superseded.log）：先记录宿主空闲内存与 docker stats（写 logs/exp08/timing/<同名>.env），
# 再用 scripts/run_sql.sh 在同一个 obclient 会话里执行整份计时 SQL（日志 logs/exp08/timing/<同名>.log），
# 结束后再记一次 docker stats。被测语句都只返回 1 行或几十行，结果原样保留在日志里。
# 用法: bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t822_view_with.sql
# ---------------------------------------------------------------------------
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../scripts/_env.sh
source "$HERE/../../../scripts/_env.sh"
SQL_FILE="${1:?用法: run_timing.sh <timing sql>}"
[ -f "$SQL_FILE" ] || { echo "不存在: $SQL_FILE" >&2; exit 2; }
ENVF="$LAB_ROOT/logs/exp08/timing/$(basename "${SQL_FILE%.sql}").env"
LOGF="${ENVF%.env}.log"
mkdir -p "$(dirname "$ENVF")"
# 重跑时不覆盖旧结果（P6 审查意见）：旧的 .log/.env 改名为 <同名>.<时间>.superseded.log/.env，parse_timing.py 不读它们
if [ -f "$LOGF" ]; then
  SUF="$(date -r "$LOGF" '+%Y%m%d_%H%M%S').superseded"
  mv "$LOGF" "${LOGF%.log}.$SUF.log"
  [ -f "$ENVF" ] && mv "$ENVF" "${ENVF%.env}.$SUF.env"
  echo "旧日志已改名：$(basename "${LOGF%.log}.$SUF.log")"
fi
{
  echo "start=$(date '+%F %T %z')"
  echo "host_mem=$(grep -E '^(MemTotal|MemFree)' /proc/meminfo | tr -s ' ' | tr '\n' ' ')"
  echo "docker_start=$(docker stats --no-stream --format '{{.Name}} cpu={{.CPUPerc}} mem={{.MemUsage}} ({{.MemPerc}})' "$OB_CONTAINER")"
} > "$ENVF"
bash "$LAB_ROOT/scripts/run_sql.sh" "$SQL_FILE" > /dev/null 2>&1
RC=$?
{
  echo "docker_end=$(docker stats --no-stream --format '{{.Name}} cpu={{.CPUPerc}} mem={{.MemUsage}} ({{.MemPerc}})' "$OB_CONTAINER")"
  echo "end=$(date '+%F %T %z') exit=$RC"
} >> "$ENVF"
cat "$ENVF"
exit "$RC"
