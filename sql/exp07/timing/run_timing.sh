#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 7 章计时组运行器：先记录宿主空闲内存与 docker stats（写 logs/exp07/timing/<同名>.env），
# 再用 scripts/run_sql.sh 在同一个 obclient 会话里执行整份计时 SQL（日志 logs/exp07/timing/<同名>.log），
# 结束后再记一次 docker stats。被测语句都只返回 1 行或几十行，结果原样保留在日志里。
# 用法: bash sql/exp07/timing/run_timing.sh sql/exp07/timing/t772_pruning.sql
# ---------------------------------------------------------------------------
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../scripts/_env.sh
source "$HERE/../../../scripts/_env.sh"
SQL_FILE="${1:?用法: run_timing.sh <timing sql>}"
[ -f "$SQL_FILE" ] || { echo "不存在: $SQL_FILE" >&2; exit 2; }
ENVF="$LAB_ROOT/logs/exp07/timing/$(basename "${SQL_FILE%.sql}").env"
mkdir -p "$(dirname "$ENVF")"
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
