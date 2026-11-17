#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 清理实验副本：库中所有名字匹配 ^e[0-9]{2}_ 的视图与表（eNN_<表名>），按外键依赖逆序 DROP。不碰金表。
#   - 先删视图，再删表；表按"没有其他待删表引用它"的顺序逐轮删除（子表先于父表）
#   - --keep <前缀> 可重复，保留指定前缀（如 --keep e04_）
#   - 若保留的表（或其他非待删表）有外键指向某张待删表 → 列出并中止，不删任何东西
#   - --dry-run 只打印计划（只输出到终端，不写日志）
# 用法: bash scripts/clean_copies.sh [--keep <前缀>]... [--dry-run]
# 日志: 真正删除时追加到 logs/misc/clean_copies.log；--dry-run 不写
# ---------------------------------------------------------------------------
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_env.sh
source "$SCRIPT_DIR/_env.sh"

KEEP=(); DRY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --keep) [ $# -ge 2 ] || die "--keep 需要前缀参数"; KEEP+=("$2"); shift 2 ;;
    --dry-run) DRY=1; shift ;;
    *) die "未知参数: $1（用法: clean_copies.sh [--keep <前缀>]... [--dry-run]）" ;;
  esac
done
LOG="$LAB_ROOT/logs/misc/clean_copies.log"; mkdir -p "$(dirname "$LOG")"
# dry-run 只输出到终端、不追加被 git 跟踪的日志（否则每次预演都会让工作区变脏）
[ "$DRY" -eq 1 ] && LOG=/dev/null

is_kept() { local n="$1" p; for p in "${KEEP[@]}"; do [[ "$n" == "$p"* ]] && return 0; done; return 1; }

{
  echo
  echo "-- clean_copies.sh | $(date '+%F %T %z') | keep=${KEEP[*]:-（无）} | dry_run=$DRY"

  mapfile -t ALL_VIEWS  < <(ob_q test "SELECT table_name FROM information_schema.VIEWS  WHERE table_schema='$OB_DB' AND table_name REGEXP '^e[0-9]{2}_' ORDER BY table_name")
  mapfile -t ALL_TABLES < <(ob_q test "SELECT table_name FROM information_schema.TABLES WHERE table_schema='$OB_DB' AND table_type='BASE TABLE' AND table_name REGEXP '^e[0-9]{2}_' ORDER BY table_name")
  VIEWS=(); TABLES=(); KEPT=()
  for v in "${ALL_VIEWS[@]}";  do [ -n "$v" ] || continue; if is_kept "$v"; then KEPT+=("$v(view)"); else VIEWS+=("$v"); fi; done
  for t in "${ALL_TABLES[@]}"; do [ -n "$t" ] || continue; if is_kept "$t"; then KEPT+=("$t"); else TABLES+=("$t"); fi; done
  echo "待删视图: ${VIEWS[*]:-（无）}"
  echo "待删表  : ${TABLES[*]:-（无）}"
  echo "保留    : ${KEPT[*]:-（无）}"

  declare -A TODROP=(); for t in "${TABLES[@]}"; do TODROP[$t]=1; done
  # 外键边 child -> parent（全库）
  mapfile -t EDGES < <(ob_q test "SELECT table_name, referenced_table_name FROM information_schema.REFERENTIAL_CONSTRAINTS WHERE constraint_schema='$OB_DB'")

  # 阻断检查：非待删表（保留的副本、或其他表）引用待删表
  BLOCK=()
  for e in "${EDGES[@]}"; do
    [ -n "$e" ] || continue
    c="${e%%$'\t'*}"; p="${e#*$'\t'}"
    if [ -n "${TODROP[$p]:-}" ] && [ -z "${TODROP[$c]:-}" ] && [ "$c" != "$p" ]; then BLOCK+=("$c -> $p"); fi
  done
  if [ ${#BLOCK[@]} -gt 0 ]; then
    printf '阻断：以下不删除的表有外键指向待删表：\n'; printf '  %s\n' "${BLOCK[@]}"
    die "未删除任何对象。请调整 --keep，或先手工删除这些外键。"
  fi

  # 计算删除顺序：每轮删掉"没有其他剩余待删表引用它"的表
  ORDER=(); REMAIN=("${TABLES[@]}")
  while [ ${#REMAIN[@]} -gt 0 ]; do
    declare -A REFD=()
    for e in "${EDGES[@]}"; do
      [ -n "$e" ] || continue
      c="${e%%$'\t'*}"; p="${e#*$'\t'}"
      [ "$c" = "$p" ] && continue
      for r in "${REMAIN[@]}"; do [ "$r" = "$c" ] && REFD[$p]=1; done
    done
    ROUND=(); NEXT=()
    for r in "${REMAIN[@]}"; do if [ -n "${REFD[$r]:-}" ]; then NEXT+=("$r"); else ROUND+=("$r"); fi; done
    unset REFD
    if [ ${#ROUND[@]} -eq 0 ]; then echo "检测到外键环：${NEXT[*]}，将在 foreign_key_checks=0 下一次性删除"; ORDER+=("CYCLE:${NEXT[*]}"); break; fi
    ORDER+=("${ROUND[@]}"); REMAIN=("${NEXT[@]}")
  done
  echo "删除顺序: 视图[${VIEWS[*]:-}] → 表[${ORDER[*]:-}]"

  if [ "$DRY" -eq 1 ]; then echo "dry-run：未执行任何 DROP"; exit 0; fi

  for v in "${VIEWS[@]}"; do ob_q test "DROP VIEW IF EXISTS \`$v\`"; echo "DROP VIEW $v ok"; done
  for t in "${ORDER[@]}"; do
    if [[ "$t" == CYCLE:* ]]; then
      stmts="SET SESSION foreign_key_checks = 0; SET SESSION recyclebin = 0;"
      for x in ${t#CYCLE:}; do stmts+=" DROP TABLE IF EXISTS \`$x\`;"; done
      ob_q test "$stmts"; echo "DROP（环）${t#CYCLE:} ok"
    else
      ob_q test "SET SESSION recyclebin = 0; DROP TABLE IF EXISTS \`$t\`"; echo "DROP TABLE $t ok"
    fi
  done

  echo "清理后剩余的 eNN_ 对象："
  ob_q test "SELECT table_name, table_type FROM information_schema.TABLES WHERE table_schema='$OB_DB' AND table_name REGEXP '^e[0-9]{2}_' ORDER BY table_name" || true
  echo "（以上为空表示没有）"
} 2>&1 | tee -a "$LOG"
exit "${PIPESTATUS[0]}"
