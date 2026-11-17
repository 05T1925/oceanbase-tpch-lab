#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 6 章 · 按 trace_id 统计 observer.log*（含已轮转文件）中的日志行数与级别分布。
# 用法: bash sql/exp06/t3_grep.sh <输出日志名> <sql 日志>...
#   从 sql 日志里取 "| tid_<标签> |" 表头下一行的 trace_id（由 SELECT LAST_TRACE_ID() AS tid_<标签> 产生），
#   逐个在容器 /root/ob/log/observer.log* 中 grep，结果写 logs/exp06/sh_<输出日志名>.log。
# ---------------------------------------------------------------------------
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 2
OUT="$1"; shift
PAIRS=$(awk '/^\| tid_[a-z0-9_]+ +\|$/ {gsub(/[| ]/, ""); lab=$0; next}
             lab != "" && /^\| Y[0-9A-F]+-[0-9A-F]+-[0-9]+-[0-9]+ +\|$/ {gsub(/[| ]/, ""); print lab, $0; lab=""}' "$@")
[ -n "$PAIRS" ] || { echo "没有在 $* 中找到 tid_ 行" >&2; exit 2; }
CMD='cd /root/ob/log; while read lab tid; do n=$(cat observer.log* | grep -c -F "$tid"); lv=$(cat observer.log* | grep -F "$tid" | awk "{print \$3}" | sort | uniq -c | tr -s " " | tr "\n" ";"); printf "%-22s %s  lines=%-5s levels=%s\n" "$lab" "$tid" "$n" "$lv"; done <<EOF
'"$PAIRS"'
EOF'
bash sql/exp06/sh_run.sh -n "$OUT" "按 trace_id 统计 observer.log* 行数（来源：$*）" "$CMD"
