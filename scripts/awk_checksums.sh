#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 在宿主机上用 awk 直接读原始 txt（不经过 OceanBase），计算与 verify_tpch.sql 同口径的校验值，
# 作为"导入是否正确"的独立交叉验证。输出 item<TAB>value，与 verify_tpch 的 [1][3][4] 段逐项可比。
# 金额按"分"做整数累加（双精度在 2^53 以内对整数精确），避免浮点累加误差。
# 用法: bash scripts/awk_checksums.sh [日志路径]    默认 logs/exp02/awk_checksums.log
# ---------------------------------------------------------------------------
# Git Bash 坑：MSYS 的 gawk（和 grep 一样）默认文本模式读文件会吞掉行尾 \r，
# 必须 BINMODE=1（输入按二进制读），否则"CRLF 行数"恒为 0、末列长度也少算 1。脚本开头自测一次。
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_env.sh
source "$SCRIPT_DIR/_env.sh"
awk() { command awk -v BINMODE=1 "$@"; }

LOG="${1:-logs/exp02/awk_checksums.log}"
case "$LOG" in /*|[A-Za-z]:*) ;; *) LOG="$LAB_ROOT/$LOG" ;; esac
mkdir -p "$(dirname "$LOG")"
D="$TPCH_SRC"

# 公共 awk 函数：cents("123.45") -> 12345（支持负号、整数、1 位小数）；fmt(c) -> "123.45"
AWK_LIB='
function cents(s,   neg, n, a, ip, fp) {
  neg = (substr(s, 1, 1) == "-"); if (neg) s = substr(s, 2)
  n = split(s, a, "."); ip = a[1] + 0
  fp = (n > 1) ? substr(a[2] "00", 1, 2) + 0 : 0
  return neg ? -(ip * 100 + fp) : (ip * 100 + fp)
}
function fmt(c,   neg) { neg = (c < 0); if (neg) c = -c; return sprintf("%s%d.%02d", neg ? "-" : "", int(c / 100), c % 100) }
'

{
  echo "-- awk_checksums.sh | $(date '+%F %T %z') | $(awk --version | head -1)"
  echo "-- src=$D"
  SELFTEST=$(printf 'a|1\r\nb|2\r\n' | awk '{ if (/\r$/) cr++ } END { print cr + 0 }')
  echo "-- 自测：2 行 CRLF 文本中识别出以 \\r 结尾的行数 = $SELFTEST（必须为 2，否则下面的 CR 统计不可信）"
  [ "$SELFTEST" = "2" ] || die "awk 吞掉了 \\r，BINMODE 未生效"
  echo
  echo "## [1] 行数（wc -l）与 CRLF 行数（awk 统计以 \\r 结尾的行）"
  for t in "${GOLD_TABLES[@]}"; do
    awk -v t="$t" '{ if (/\r$/) cr++ } END { printf "rows.%s\t%d\n", t, NR; printf "crlf_lines.%s\t%d\n", t, cr }' "$D/$t.txt"
  done
  echo
  echo "## [3] 末列（去掉 \\r 后）最大长度 / 定义上限；以及带着 \\r 时的最大长度"
  declare -A LIM=([region]=152 [nation]=152 [supplier]=101 [part]=23 [partsupp]=199 [customer]=117 [orders]=79 [lineitem]=44)
  declare -A COL=([region]=r_comment [nation]=n_comment [supplier]=s_comment [part]=p_comment [partsupp]=ps_comment [customer]=c_comment [orders]=o_comment [lineitem]=l_comment)
  for t in "${GOLD_TABLES[@]}"; do
    awk -F'|' -v t="$t" -v c="${COL[$t]}" -v lim="${LIM[$t]}" '
      { raw = length($NF); s = $NF; sub(/\r$/, "", s); if (length(s) > m) m = length(s); if (raw > mr) mr = raw }
      END { printf "maxlen.%s.%s/%s\t%d\t(带\\r时=%d，%s)\n", t, c, lim, m, mr, (mr <= lim ? "仍不超上限→会静默入库" : "超上限→严格模式会报错") }' "$D/$t.txt"
  done
  echo
  echo "## [4] 数值/日期校验和"
  awk -F'|' "$AWK_LIB"'
    { ep += cents($6); q += cents($5); d = $11; if (min == "" || d < min) min = d; if (d > max) max = d }
    END { printf "sum.lineitem.l_extendedprice\t%s\n", fmt(ep); printf "sum.lineitem.l_quantity\t%s\n", fmt(q);
          printf "min.lineitem.l_shipdate\t%s\n", min; printf "max.lineitem.l_shipdate\t%s\n", max }' "$D/lineitem.txt"
  awk -F'|' "$AWK_LIB"'{ s += cents($4) } END { printf "sum.orders.o_totalprice\t%s\n", fmt(s) }'      "$D/orders.txt"
  awk -F'|' "$AWK_LIB"'{ s += cents($4) } END { printf "sum.partsupp.ps_supplycost\t%s\n", fmt(s) }'  "$D/partsupp.txt"
  awk -F'|' "$AWK_LIB"'{ s += cents($6) } END { printf "sum.customer.c_acctbal\t%s\n", fmt(s) }'      "$D/customer.txt"
  awk -F'|' "$AWK_LIB"'{ s += cents($6) } END { printf "sum.supplier.s_acctbal\t%s\n", fmt(s) }'      "$D/supplier.txt"
  awk -F'|' "$AWK_LIB"'{ s += cents($8) } END { printf "sum.part.p_retailprice\t%s\n", fmt(s) }'      "$D/part.txt"
  echo
  echo "-- awk_checksums.sh | done $(date '+%F %T %z')"
} 2>&1 | tee "$LOG"
