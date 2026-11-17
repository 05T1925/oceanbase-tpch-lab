#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 6 章 · T5：按 trace_id 在 observer.log* 与 trace.log 中找慢查询记录
# 用法: bash sql/exp06/t5_grep.sh   （读 logs/exp06/t5_slow_sql_err.log 里的 tid_t5_*）
#   observer.log*：该 trace_id 的行数、级别分布、[slow query] / [err query] 强制打印行（截取前 600 字符）
#   trace.log    ：该 trace_id 的行数与 span 名称（JSON 的 "name" 字段）
# ---------------------------------------------------------------------------
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 2
PAIRS=$(awk '/^\| tid_[a-z0-9_]+ +\|$/ {gsub(/[| ]/, ""); lab=$0; next}
             lab != "" && /^\| Y[0-9A-F]+-[0-9A-F]+-[0-9]+-[0-9]+ +\|$/ {gsub(/[| ]/, ""); print lab, $0; lab=""}' logs/exp06/t5_slow_sql_err.log)
CMD='cd /root/ob/log; while read lab tid; do
  echo "== $lab $tid";
  echo "  observer.log* 行数: $(cat observer.log* | grep -c -F "$tid")  级别: $(cat observer.log* | grep -F "$tid" | awk "{print \$3}" | sort | uniq -c | tr -s " " | tr "\n" ";")";
  cat observer.log* | grep -F "$tid" | grep -E "\[(slow|err) query\]" | cut -c1-600 | sed "s/^/  /";
  echo "  trace.log 行数: $(grep -c -F "$tid" trace.log)  span: $(grep -F "$tid" trace.log | grep -o "\"name\":\"[a-z_]*\"" | cut -d: -f2 | tr -d "\"" | tr "\n" " ")";
done <<EOF
'"$PAIRS"'
EOF'
bash sql/exp06/sh_run.sh -n t5_grep "按 trace_id 找慢查询：observer.log* 的 [slow query] 与 trace.log 的 span（来源 logs/exp06/t5_slow_sql_err.log）" "$CMD"
