#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 8 章 · 方法论 2 的对照运行器：与 scripts/run_sql.sh 完全相同的 obclient 参数，唯一区别是【不加 -c】。
# 只用于 sql/exp08/t231b_hint_c.sql，日志写 logs/exp08/t231b_hint_c.noc.log（不改共享脚本 run_sql.sh 的接口）。
# 用法：bash sql/exp08/t231b_run_noc.sh
# ---------------------------------------------------------------------------
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../scripts/_env.sh
source "$HERE/../../scripts/_env.sh"
SQL_FILE="$HERE/t231b_hint_c.sql"
LOG_FILE="$LAB_ROOT/logs/exp08/t231b_hint_c.noc.log"
T0=$(date +%s)
printf '%s\n' "-- t231b_run_noc.sh | start=$(date '+%F %T %z') | sql=sql/exp08/t231b_hint_c.sql | tenant=$OB_TENANT db=$OB_DB conn=tcp:$OB_PORT | obclient 参数：-vvv -t --unbuffered（与 run_sql.sh 相比【去掉了 -c】）" | tee "$LOG_FILE"
docker exec -i "$OB_CONTAINER" obclient -h127.0.0.1 -P"$OB_PORT" -u"root@$OB_TENANT" -p"$OB_TEST_PWD" \
  -vvv -t --unbuffered --default-character-set=utf8mb4 -D "$OB_DB" < "$SQL_FILE" 2>&1 | tee -a "$LOG_FILE"
RC=${PIPESTATUS[0]}
printf -- '-- t231b_run_noc.sh | end=%s | exit=%s | wall=%ss | log=logs/exp08/t231b_hint_c.noc.log\n' "$(date '+%F %T %z')" "$RC" "$(( $(date +%s) - T0 ))" | tee -a "$LOG_FILE"
exit "$RC"
