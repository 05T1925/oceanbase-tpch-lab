#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 6 章 · T6-② B / C：1 万条单行 INSERT —— txn：放在一个显式事务里；auto：逐条自动提交
# 用法: bash sql/exp06/t6c_row_inserts.sh txn|auto <起始 id>
#   语句在宿主上用 awk 生成，经管道送进容器内的 obclient（docker exec -i … obclient），
#   obclient 与 observer 都在容器内，往返走容器回环，不经过宿主 → Docker Desktop 的转发（P5 的每行约 1.1 ms 往返不在这里）。
#   B、C 发出的语句完全相同，只差提交次数（1 次 vs 10000 次）→ (C − B) / 9999 ≈ 每次提交的代价。
#   快照与 t6b_redo_single_txn.sql 相同（同一会话内读 GV$OB_LOG_STAT / GV$OB_UNITS / GV$OB_MEMSTORE）。
#   输出 logs/exp06/t6c_row_inserts_<模式>.log：头部写明命令与生成语句样例；obclient 用 -B（制表符分隔、带列名），不回显 1 万条 INSERT。
# ---------------------------------------------------------------------------
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 2
source scripts/_env.sh
MODE="${1:-}"; START="${2:-}"; N=10000
case "$MODE" in txn|auto) ;; *) echo "用法: bash sql/exp06/t6c_row_inserts.sh txn|auto <起始 id>" >&2; exit 2 ;; esac
[[ "$START" =~ ^[0-9]+$ ]] || { echo "起始 id 必须是整数" >&2; exit 2; }
END=$((START + N - 1))
LOG="logs/exp06/t6c_row_inserts_${MODE}.log"

snap() {
  printf "SELECT '%s' AS snap, NOW(6) AS t_bj, (SELECT end_lsn FROM oceanbase.GV\$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_end, (SELECT end_lsn FROM oceanbase.GV\$OB_LOG_STAT WHERE ls_id = 1) AS ls1_end, (SELECT begin_lsn FROM oceanbase.GV\$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_begin, (SELECT base_lsn FROM oceanbase.GV\$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_base, (SELECT log_disk_in_use FROM oceanbase.GV\$OB_UNITS) AS in_use, (SELECT ROUND(100 * log_disk_in_use / log_disk_size, 2) FROM oceanbase.GV\$OB_UNITS) AS used_pct, (SELECT memstore_used FROM oceanbase.GV\$OB_MEMSTORE) AS memstore_used, (SELECT freeze_cnt FROM oceanbase.GV\$OB_MEMSTORE) AS freeze_cnt;\n" "$1"
}
rows() {
  seq "$START" "$END" | awk '{printf "INSERT INTO e06_redo_test (id, k, v, d) VALUES (%d, %d, RPAD(%d, 100, \x27x\x27), DATE \x272020-01-01\x27);\n", $1, $1 % 100, $1}'
}
gen() {
  echo "SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();"
  echo "SET ob_query_timeout = 600000000;"
  snap "S idle-start ($MODE)"; echo "SELECT SLEEP(10) AS idle_10s;"; snap "S idle-end/start ($MODE)"
  if [ "$MODE" = "txn" ]; then echo "START TRANSACTION;"; else echo "SET autocommit = 1;"; fi
  echo "SELECT @@autocommit AS autocommit_now;"
  rows
  if [ "$MODE" = "txn" ]; then snap "in-txn before COMMIT ($MODE)"; echo "COMMIT;"; fi
  snap "S end ($MODE)"
  echo "SELECT COUNT(*) AS rows_inserted, MIN(id), MAX(id), SUM(LENGTH(v)) AS v_bytes FROM e06_redo_test WHERE id BETWEEN $START AND $END;"
}

{
  echo "-- t6c_row_inserts.sh | start=$(date '+%F %T %z') | mode=$MODE ids=$START..$END (n=$N)"
  echo "\$ bash sql/exp06/t6c_row_inserts.sh $MODE $START   # 生成语句 | docker exec -i $OB_CONTAINER obclient -h127.0.0.1 -P$OB_PORT -uroot@test -p*** -D$OB_DB -B --unbuffered"
  echo "-- 生成的语句共 $(gen | wc -l) 行；前 8 行与最后 4 行如下（中间省略 $((N - 2)) 条同形 INSERT）："
  gen | sed -n '1,8p' | cut -c1-200
  echo "-- …"
  gen | tail -4 | cut -c1-200
  echo "-- obclient 输出："
} | tee "$LOG"
T0=$(date +%s.%N)
gen | docker exec -i "$OB_CONTAINER" obclient -h127.0.0.1 -P"$OB_PORT" -uroot@test -p"$OB_TEST_PWD" -D"$OB_DB" -B --unbuffered 2>&1 | tee -a "$LOG"
RC=${PIPESTATUS[1]}
T1=$(date +%s.%N)
# 宿主 Git Bash 没有 bc（txn 那次运行的末行 host_wall 因此为 0.000s，计时以快照的 NOW(6) 为准），改用 awk
printf -- '-- t6c_row_inserts.sh | end=%s | exit=%s | host_wall=%ss\n' "$(date '+%F %T %z')" "$RC" "$(awk -v a="$T0" -v b="$T1" 'BEGIN { printf "%.3f", b - a }')" | tee -a "$LOG"
exit "$RC"
