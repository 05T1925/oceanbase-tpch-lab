#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 金表机读比对：以 sql/exp02/verify_tpch.sql 为唯一口径（无表头 TSV 模式执行），
# 抽出 item<TAB>value 行，与基线 sql/exp02/gold_baseline.tsv 逐项 diff。
# 用法:
#   bash scripts/check_gold.sh          比对；一致退出 0，不一致打印差异并退出 1
#   bash scripts/check_gold.sh --save   把当前值写成基线（只在 P1 awk 交叉验证通过后用一次；之后改基线须审查窗口同意）
# 人读证据仍用：bash scripts/run_sql.sh sql/exp02/verify_tpch.sql
# ---------------------------------------------------------------------------
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_env.sh
source "$SCRIPT_DIR/_env.sh"

BASE="$LAB_ROOT/sql/exp02/gold_baseline.tsv"
VERIFY="$LAB_ROOT/sql/exp02/verify_tpch.sql"

CUR="$(docker exec -i "$OB_CONTAINER" obclient -h127.0.0.1 -P"$OB_PORT" -uroot@"$OB_TENANT" $(pwd_arg "$OB_TEST_PWD") \
        -D "$OB_DB" -N -B < "$VERIFY" | tr -d '\r' | grep -E '^(rows|cr_probe|cr|maxlen|sum|min|max|crc|ddl)\.')"
N=$(printf '%s\n' "$CUR" | wc -l | tr -d ' ')

if [ "${1:-}" = "--save" ]; then
  {
    echo "# 金表基线（由 scripts/check_gold.sh --save 生成于 $(date '+%F %T %z')，OB $(ob_q test 'SELECT VERSION()')）"
    echo "# 口径：sql/exp02/verify_tpch.sql；sum/min/max 已与宿主机 awk（logs/exp02/awk_checksums.log）交叉验证一致"
    printf '%s\n' "$CUR"
  } > "$BASE"
  echo "已写入基线 ${BASE#"$LAB_ROOT"/}（$N 项）"; exit 0
fi

[ -f "$BASE" ] || die "基线文件不存在：${BASE#"$LAB_ROOT"/}"
if DIFF="$(diff <(grep -v '^#' "$BASE") <(printf '%s\n' "$CUR"))"; then
  echo "check_gold: PASS —— $N 项与基线完全一致（$(date '+%F %T')）"
else
  echo "check_gold: FAIL —— 与基线不一致（< 基线，> 当前）："; echo "$DIFF"; exit 1
fi
