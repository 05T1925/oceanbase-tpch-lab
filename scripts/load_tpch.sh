#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 从"空库"一键完成：建库 → 建表 → 拷数据进容器 → 设 secure_file_priv（本地 socket，业务租户）
#                  → 导入 → verify（加约束前）→ 加 8 PK + 8 FK → verify → 与金表基线比对
# 前提：容器已启动（bash scripts/ob_up.sh）；库中不存在 8 张金表（已存在请用 reset_tpch.sh）。
# 用法: bash scripts/load_tpch.sh [--logdir <目录，相对仓库根>]
#        默认日志目录 logs/exp02/load_<时间戳>/（不覆盖 P1 首次导入的 logs/exp02/*.log）
# ---------------------------------------------------------------------------
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_env.sh
source "$SCRIPT_DIR/_env.sh"

LOGDIR="logs/exp02/load_$(date +%Y%m%d_%H%M%S)"
while [ $# -gt 0 ]; do
  case "$1" in
    --logdir) LOGDIR="$2"; shift 2 ;;
    *) die "未知参数: $1（用法: load_tpch.sh [--logdir <目录>]）" ;;
  esac
done
cd "$LAB_ROOT"
mkdir -p "$LOGDIR"
SUMMARY=()
T_ALL=$(date +%s)

# sql_step <步骤名> <日志文件名> [run_sql 选项...] <sql文件>：日志写入 $LOGDIR，终端只打印结果行
sql_step() {
  local name="$1" logname="$2"; shift 2
  local t0; t0=$(date +%s); log_step "$name"
  if bash "$SCRIPT_DIR/run_sql.sh" -o "$LOGDIR/$logname" "$@" >/dev/null; then
    SUMMARY+=("$(printf '%-30s %5ss  %s' "$name" $(( $(date +%s) - t0 )) "$LOGDIR/$logname")")
    echo "ok（$(( $(date +%s) - t0 ))s）→ $LOGDIR/$logname"
  else
    tail -40 "$LOGDIR/$logname"; die "步骤失败：$name（日志 $LOGDIR/$logname）"
  fi
}

log_step "前置检查"
[ "$(docker inspect -f '{{.State.Running}}' "$OB_CONTAINER" 2>/dev/null)" = "true" ] || die "容器 $OB_CONTAINER 未运行，先 bash scripts/ob_up.sh"
IN_LIST="'$(IFS=,; echo "${GOLD_TABLES[*]}" | sed "s/,/','/g")'"
EXISTING=$(OB_Q_DB="" ob_q test "SELECT COUNT(*) FROM information_schema.TABLES WHERE table_schema='$OB_DB' AND table_name IN ($IN_LIST)")
[ "$EXISTING" = "0" ] || die "库 $OB_DB 中已存在 $EXISTING 张金表；要重建请用 bash scripts/reset_tpch.sh --yes"
echo "容器运行中；库中无金表；日志目录 $LOGDIR"

sql_step "00 建库"                    00_create_database.log   -D - sql/exp02/00_create_database.sql
sql_step "01 建表（无约束）"          01_create_tables.log     sql/exp02/01_create_tables.sql

t0=$(date +%s); log_step "拷数据进容器"
if ! bash "$SCRIPT_DIR/copy_tpch_data.sh" "$LOGDIR/copy_data.log" >/dev/null 2>&1; then
  tail -20 "$LOGDIR/copy_data.log"; die "拷数据失败（日志 $LOGDIR/copy_data.log）"
fi
grep -E '\| OK|FAIL|中转' "$LOGDIR/copy_data.log" || true
SUMMARY+=("$(printf '%-30s %5ss  %s' "拷数据进容器" $(( $(date +%s) - t0 )) "$LOGDIR/copy_data.log")")

sql_step "02b secure_file_priv(socket)" 02b_sfp_set_socket.log   -S sql/exp02/02b_sfp_set_socket.sql
sql_step "02c secure_file_priv 核对"    02c_sfp_check.log        sql/exp02/02c_sfp_check.sql
sql_step "02 导入 8 表"                 02_load.log              sql/exp02/02_load.sql
grep -E 'rows affected \([0-9.]+ sec\)' "$LOGDIR/02_load.log" | grep -v '^Query OK, 0 rows' | sed 's/^/    /'
sql_step "verify（加约束前）"           verify_tpch_after_load.log sql/exp02/verify_tpch.sql
sql_step "03 加 8 PK + 8 FK"            03_constraints.log       sql/exp02/03_constraints.sql
sql_step "verify（加约束后）"           verify_tpch.log          sql/exp02/verify_tpch.sql

if [ -f "$LAB_ROOT/sql/exp02/gold_baseline.tsv" ]; then
  t0=$(date +%s); log_step "与金表基线比对"
  if ! bash "$SCRIPT_DIR/check_gold.sh" > "$LOGDIR/check_gold.log" 2>&1; then
    cat "$LOGDIR/check_gold.log"; die "与金表基线不一致（$LOGDIR/check_gold.log）"
  fi
  cat "$LOGDIR/check_gold.log"
  SUMMARY+=("$(printf '%-30s %5ss  %s' "与金表基线比对" $(( $(date +%s) - t0 )) "$LOGDIR/check_gold.log")")
else
  echo "（尚无 sql/exp02/gold_baseline.tsv，跳过基线比对）"
fi

{
  echo "-- load_tpch.sh 汇总 | 结束 $(date '+%F %T %z') | 总耗时 $(( $(date +%s) - T_ALL ))s"
  printf '%s\n' "${SUMMARY[@]}"
} | tee "$LOGDIR/load_summary.log"
