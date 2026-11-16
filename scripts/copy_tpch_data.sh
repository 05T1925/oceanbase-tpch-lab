#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 把 8 个 TPC-H txt 从课程资料目录（只读）docker cp 到容器 /root/tpch/，并在容器内核对行数与 CR 数。
# 中文源路径若导致 docker cp 失败，自动先复制到 ASCII 中转目录 $TPCH_TRANSIT 再 cp。
# 用法: bash scripts/copy_tpch_data.sh [日志路径]     默认 logs/exp02/copy_data.log
# 注意：MSYS_NO_PATHCONV=1 后 Git Bash 不再自动转换路径，传给 docker.exe 的本地路径必须先 cygpath -w。
# ---------------------------------------------------------------------------
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_env.sh
source "$SCRIPT_DIR/_env.sh"

LOG="${1:-logs/exp02/copy_data.log}"
case "$LOG" in /*|[A-Za-z]:*) ;; *) LOG="$LAB_ROOT/$LOG" ;; esac
mkdir -p "$(dirname "$LOG")"

{
  echo "-- copy_tpch_data.sh | $(date '+%F %T %z') | src=$TPCH_SRC | dst=$OB_CONTAINER:$TPCH_IN_CONTAINER"
  docker exec "$OB_CONTAINER" mkdir -p "$TPCH_IN_CONTAINER"
  for t in "${GOLD_TABLES[@]}"; do
    src="$TPCH_SRC/$t.txt"
    [ -f "$src" ] || die "源文件不存在: $src"
    if docker cp "$(cygpath -w "$src")" "$OB_CONTAINER:$TPCH_IN_CONTAINER/$t.txt" >/dev/null 2>&1; then
      echo "docker cp $t.txt: ok (直接从中文路径)"
    else
      echo "docker cp $t.txt: 中文路径失败，改走中转目录 $TPCH_TRANSIT"
      mkdir -p "$TPCH_TRANSIT"; cp "$src" "$TPCH_TRANSIT/$t.txt"
      docker cp "$(cygpath -w "$TPCH_TRANSIT/$t.txt")" "$OB_CONTAINER:$TPCH_IN_CONTAINER/$t.txt" >/dev/null
      echo "docker cp $t.txt: ok (经中转目录)"
    fi
  done

  echo
  echo "\$ docker exec $OB_CONTAINER ls -l $TPCH_IN_CONTAINER"
  docker exec "$OB_CONTAINER" ls -l "$TPCH_IN_CONTAINER"
  echo
  echo "表名 | 期望行数 | 容器内 wc -l | 容器内 CR(\\r) 个数 | 结论"
  fail=0
  for t in "${GOLD_TABLES[@]}"; do
    f="$TPCH_IN_CONTAINER/$t.txt"
    lines=$(docker exec "$OB_CONTAINER" sh -c "wc -l < '$f'" | tr -d ' \r')
    crs=$(docker exec "$OB_CONTAINER" sh -c "tr -cd '\\r' < '$f' | wc -c" | tr -d ' \r')
    if [ "$lines" = "${GOLD_ROWS[$t]}" ] && [ "$crs" = "$lines" ]; then ok="OK（行数一致，每行一个 CR = CRLF）"; else ok="FAIL"; fail=1; fi
    echo "$t | ${GOLD_ROWS[$t]} | $lines | $crs | $ok"
  done
  echo
  echo "\$ head -c 120 region.txt | od -c   # 行尾应为 \\r \\n"
  docker exec "$OB_CONTAINER" sh -c "head -c 120 '$TPCH_IN_CONTAINER/region.txt' | od -c | head -8"
  [ "$fail" -eq 0 ] || die "行数或 CR 数与期望不符"
  echo "-- copy_tpch_data.sh | done $(date '+%F %T %z')"
} 2>&1 | tee "$LOG"
exit "${PIPESTATUS[0]}"
