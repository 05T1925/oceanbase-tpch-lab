#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 重建 8 张金表：检查 → 按外键依赖逆序 DROP 金表 → 调用 load_tpch.sh（含基线比对）
#   - 不 DROP DATABASE；不动 eNN_ 副本表/视图；
#   - 若有非金表（副本等）的外键指向金表，DROP 金表必然失败 → 先列出并中止（不删任何东西），
#     请先 bash scripts/clean_copies.sh 清掉这些副本（或手工删其外键）再 reset。
# 用法: bash scripts/reset_tpch.sh --yes        （不带 --yes 只打印将要做的事）
# 日志: logs/exp02/reset_<时间戳>/
# ---------------------------------------------------------------------------
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_env.sh
source "$SCRIPT_DIR/_env.sh"
cd "$LAB_ROOT"

IN_LIST="'$(IFS=,; echo "${GOLD_TABLES[*]}" | sed "s/,/','/g")'"
REVERSE=(); for (( i=${#GOLD_TABLES[@]}-1; i>=0; i-- )); do REVERSE+=("${GOLD_TABLES[$i]}"); done

if [ "${1:-}" != "--yes" ]; then
  echo "reset_tpch.sh 将：检查外键引用 → 依次 DROP ${REVERSE[*]} → load_tpch.sh 重建并与基线比对（约 2～3 分钟）"
  echo "确认执行请加 --yes"; exit 2
fi

TS=$(date +%Y%m%d_%H%M%S); LOGDIR="logs/exp02/reset_$TS"; mkdir -p "$LOGDIR"
T0=$(date +%s)
{
  echo "-- reset_tpch.sh | start $(date '+%F %T %z') | logdir=$LOGDIR"

  log_step "检查 1：非金表上指向金表的外键（存在则中止）"
  REFS=$(ob_q test "SELECT table_name, constraint_name, referenced_table_name FROM information_schema.REFERENTIAL_CONSTRAINTS
                    WHERE constraint_schema='$OB_DB' AND referenced_table_name IN ($IN_LIST) AND table_name NOT IN ($IN_LIST)
                    ORDER BY table_name")
  if [ -n "$REFS" ]; then
    printf 'table_name\tconstraint_name\treferenced_table\n%s\n' "$REFS"
    die "以上表的外键指向金表，DROP 金表会失败。未删除任何对象。请先 bash scripts/clean_copies.sh 清理后再 reset。"
  fi
  echo "无"

  log_step "检查 2：库中现有的非金表对象（reset 后原样保留）"
  ob_q test "SELECT table_name, table_type FROM information_schema.TABLES
             WHERE table_schema='$OB_DB' AND table_name NOT IN ($IN_LIST) ORDER BY table_name" || true
  echo "（以上为空表示没有）"

  log_step "按外键依赖逆序 DROP 金表：${REVERSE[*]}"
  for t in "${REVERSE[@]}"; do
    ts=$(date +%s%3N)
    ob_q test "SET SESSION recyclebin = 0; DROP TABLE IF EXISTS \`$t\`"
    echo "DROP TABLE IF EXISTS $t  ok（$(( $(date +%s%3N) - ts )) ms）"
  done
  ob_q test "SHOW TABLES"

  log_step "调用 load_tpch.sh 重建"
  bash "$SCRIPT_DIR/load_tpch.sh" --logdir "$LOGDIR"

  log_step "reset 完成：总耗时 $(( $(date +%s) - T0 ))s"
} 2>&1 | tee "$LOGDIR/reset_console.log"
exit "${PIPESTATUS[0]}"
