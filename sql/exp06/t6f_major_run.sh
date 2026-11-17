#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 6 章 · T6-⑥（可选）全量合并编排：先删 e06_fill → sys 发起 MAJOR FREEZE TENANT = test
#   → 每 10 s 轮询（追加到 logs/exp06/t6f_major_poll_sys.log），直到 status = IDLE 且 last_scn = frozen_scn，最多 15 分钟
#   → test 租户看结果（t6f_major_result.sql）。
# 用法: bash sql/exp06/t6f_major_run.sh
# ---------------------------------------------------------------------------
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 2
source scripts/_env.sh
bash scripts/run_sql.sh sql/exp06/t6f_drop_fill.sql
bash scripts/run_sql.sh -t sys sql/exp06/t6f_major_freeze_sys.sql
: > logs/exp06/t6f_major_poll_sys.log
for i in $(seq 1 90); do
  sleep 10
  bash scripts/run_sql.sh -t sys -a -o logs/exp06/t6f_major_poll_sys.log sql/exp06/t6f_major_poll_sys.sql >/dev/null
  ROW=$(ob_q sys "SELECT status, frozen_scn = last_scn FROM oceanbase.CDB_OB_MAJOR_COMPACTION WHERE tenant_id = 1002")
  echo "[$(date '+%T')] poll $i: $ROW"
  case "$ROW" in IDLE*1) echo "合并完成"; break ;; esac
done
bash scripts/run_sql.sh sql/exp06/t6f_major_result.sql
