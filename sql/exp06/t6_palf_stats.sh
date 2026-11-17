#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 6 章 · T6-③ PALF 慢写统计：observer.log* 中 "write log cost too much time" 的条数与 time_cost 分布
# 用法: bash sql/exp06/t6_palf_stats.sh [-n] <输出日志名> <步骤标签> [<UTC 起> <UTC 止>]...
#   每对 "起 止" 是一个统计窗口（UTC，格式 'YYYY-MM-DD HH:MM:SS'，左闭右开）；不给窗口则统计全部已保留的行。
#   按 租户(T…) × 日志流(palf_id) 输出：条数、min / p50 / p90 / max（µs）。min = 10001 说明打印阈值是 10 ms，
#   这些行只是"超过 10 ms 的慢写"，不是全部写入。行按时间排序（observer.log* 的通配顺序不是时间序）。
# ---------------------------------------------------------------------------
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 2
NEW=""; if [ "${1:-}" = "-n" ]; then NEW="-n"; shift; fi
OUT="$1"; STEP="$2"; shift 2
WINDOWS=""
while [ $# -ge 2 ]; do WINDOWS="$WINDOWS$1|$2"$'\n'; shift 2; done
[ -n "$WINDOWS" ] || WINDOWS="0000-00-00 00:00:00|9999-99-99 99:99:99"$'\n'
CMD='cd /root/ob/log && cat observer.log* | grep "write log cost too much time" \
 | sed -E "s/^\[([0-9: .-]+)\].*\]\[T([0-9]+)\]\[.*palf_id:([0-9]+).*time_cost=([0-9]+)\).*/\1|T\2|ls\3|\4/" | sort > /tmp/p8_palf.txt
echo "已保留的慢写行: $(wc -l < /tmp/p8_palf.txt)，最早 $(head -1 /tmp/p8_palf.txt | cut -c1-19)，最晚 $(tail -1 /tmp/p8_palf.txt | cut -c1-19)（UTC）"
while IFS="|" read from to; do
  [ -n "$from" ] || continue
  echo "== 窗口 [$from, $to) UTC"
  awk -F"|" -v f="$from" -v t="$to" "\$1 >= f && \$1 < t" /tmp/p8_palf.txt > /tmp/p8_w.txt
  echo "  租户 日志流 条数 min p50 p90 max(µs)"
  for k in $(cut -d"|" -f2,3 /tmp/p8_w.txt | sort -u); do
    awk -F"|" -v k="$k" "\$2\"|\"\$3 == k {print \$4}" /tmp/p8_w.txt | sort -n > /tmp/p8_v.txt
    n=$(wc -l < /tmp/p8_v.txt); p50=$(( (n + 1) / 2 )); p90=$(( n * 9 / 10 )); [ $p90 -ge 1 ] || p90=1
    echo "  $(echo $k | tr "|" " ") $n $(head -1 /tmp/p8_v.txt) $(sed -n "${p50}p" /tmp/p8_v.txt) $(sed -n "${p90}p" /tmp/p8_v.txt) $(tail -1 /tmp/p8_v.txt)"
  done
done <<EOF
'"$WINDOWS"'EOF
echo "[每 10 分钟条数（全部租户，UTC）]"; cut -c1-15 /tmp/p8_palf.txt | uniq -c
rm -f /tmp/p8_palf.txt /tmp/p8_w.txt /tmp/p8_v.txt'
bash sql/exp06/sh_run.sh $NEW "$OUT" "$STEP" "$CMD"
