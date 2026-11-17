#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 8 章 · 2.1：把两条查询的 EXPLAIN FORMAT=JSON 另存为 .json 文件（任务卡"保存为 .json"）。
# run_sql.sh 用表格输出（-t），JSON 被包在表格竖线里；这里用 obclient -N -s -r（不输出列名、静默、原样输出）
# 取纯文本，再用 Python 的 json 模块校验能否解析。
# 用法：bash sql/exp08/t21_save_json.sh   → logs/exp08/t21_q1_plan.json、t21_q2_plan.json、t21_save_json.log
# ---------------------------------------------------------------------------
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../scripts/_env.sh
source "$HERE/../../scripts/_env.sh"
OUT="$LAB_ROOT/logs/exp08"
LOG="$OUT/t21_save_json.log"
Q1="EXPLAIN FORMAT = JSON SELECT p.p_partkey FROM part p, partsupp ps WHERE p.p_retailprice < 920 AND ps.ps_suppkey = 5 AND p.p_partkey = ps.ps_partkey"
Q2="EXPLAIN FORMAT = JSON SELECT c.c_name, c.c_phone FROM customer c, nation n WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey"
{
  echo "-- t21_save_json | $(date '+%F %T %z') | obclient -N -s -r 原样输出 EXPLAIN FORMAT=JSON"
  for i in 1 2; do
    q="Q$i"; f="$OUT/t21_q${i}_plan.json"
    echo "\$ ${!q}  > logs/exp08/$(basename "$f")"
    docker exec -i "$OB_CONTAINER" obclient -h127.0.0.1 -P"$OB_PORT" -u"root@$OB_TENANT" -p"$OB_TEST_PWD" -D"$OB_DB" -N -s -r -e "${!q}" > "$f"
    echo "exit=$? bytes=$(wc -c < "$f")"
    python -c "import json,sys; d=json.load(open(sys.argv[1],encoding='utf-8')); print('json ok: 顶层算子', repr(d['OPERATOR']), 'EST.ROWS', d['EST.ROWS'], 'EST.TIME(us)', d['EST.TIME(us)'])" "$(cygpath -w "$f")"
  done
  echo "-- end $(date '+%F %T %z')"
} 2>&1 | tee "$LOG"
