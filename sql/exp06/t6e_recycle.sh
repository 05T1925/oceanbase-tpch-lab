#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 6 章 · T6-⑤ 日志回收：受控写入，使 test 租户日志盘占用跨过 log_disk_utilization_threshold = 80%，观察回收
# 用法: bash sql/exp06/t6e_recycle.sh
#   预探与 t6a：占用约 78.5%，日志盘已用按字节随 LSN 增长；LS 1001 的 base_lsn（最大可回收位点）已在第 40 块，
#   第 0～39 块"可回收但未回收"——因为还没到 80%。
#   做法：新副本 e06_fill(id, v VARCHAR(2000))，每批一个事务 INSERT … SELECT 5000 行（v = 2000 字符，约 10 MB redo），
#   每批后快照；一旦 used_pct ≥ 80 立即停写，之后只轮询（每 5 s，最多 24 次）直到 begin_lsn 前移；
#   安全线：used_pct ≥ 85 立即停写（任务卡红线 90%）；最多 8 批（约 80 MB）。
#   前后各用 sh_run 记录 clog 目录中的块文件数（logs/exp06/sh_t6e_clog_files.log）。
#   输出 logs/exp06/t6e_recycle.log。
# ---------------------------------------------------------------------------
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 2
source scripts/_env.sh
LOG="logs/exp06/t6e_recycle.log"; MAXB=8; STOP_PCT=85; CROSS_PCT=80
q() { docker exec -i "$OB_CONTAINER" obclient -h127.0.0.1 -P"$OB_PORT" -uroot@test -p"$OB_TEST_PWD" -D"$OB_DB" -B --unbuffered 2>&1; }
snap() {
  printf "SELECT '%s' AS snap, NOW(6) AS t_bj, s.end_lsn AS ls1001_end, s.begin_lsn AS ls1001_begin, s.base_lsn AS ls1001_base, u.log_disk_in_use AS in_use, ROUND(100 * u.log_disk_in_use / u.log_disk_size, 2) AS used_pct, (SELECT memstore_used FROM oceanbase.GV\$OB_MEMSTORE) AS memstore_used FROM oceanbase.GV\$OB_LOG_STAT s, oceanbase.GV\$OB_UNITS u WHERE s.ls_id = 1001;\n" "$1"
}
FILES='cd /root/ob/store/clog && echo "tenant_1002/1001/log 块数: $(ls tenant_1002/1001/log | wc -l)（编号 $(ls tenant_1002/1001/log | sort -n | head -1)..$(ls tenant_1002/1001/log | sort -n | tail -1)）；log_pool 64MiB 块数: $(find log_pool -type f -size 65536k | wc -l)"; du -sh /root/ob/store/clog'

{ echo "-- t6e_recycle.sh | start=$(date '+%F %T %z') | 每批 5000 行 × 2000 字符；停写条件 used_pct ≥ $CROSS_PCT（转入轮询）或 ≥ $STOP_PCT（安全线）；最多 $MAXB 批"
  echo "\$ bash sql/exp06/t6e_recycle.sh   # 每步: printf '<SQL>' | docker exec -i $OB_CONTAINER obclient -h127.0.0.1 -P$OB_PORT -uroot@test -p*** -D$OB_DB -B --unbuffered"; } | tee "$LOG"
bash sql/exp06/sh_run.sh -n t6e_clog_files "回收前：clog 块文件数" "$FILES" >/dev/null

{ echo "SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();"
  echo "SET ob_query_timeout = 600000000;"
  echo "CREATE TABLE e06_fill (id INT PRIMARY KEY, v VARCHAR(2000) NOT NULL);"
  snap "R0 before"; } | q | tee -a "$LOG"

crossed=0
for i in $(seq 1 "$MAXB"); do
  echo "-- batch $i: INSERT INTO e06_fill SELECT o_orderkey, RPAD(o_orderkey, 2000, 'y') FROM orders ORDER BY o_orderkey LIMIT 5000 OFFSET $(( (i - 1) * 5000 ))" | tee -a "$LOG"
  OUT=$({ echo "SET ob_query_timeout = 600000000;"
          echo "INSERT INTO e06_fill SELECT o_orderkey, RPAD(o_orderkey, 2000, 'y') FROM orders ORDER BY o_orderkey LIMIT 5000 OFFSET $(( (i - 1) * 5000 ));"
          snap "R$i after batch $i"; } | q)
  printf '%s\n' "$OUT" | tee -a "$LOG"
  LAST=$(printf '%s\n' "$OUT" | grep "^R$i after")
  BEGIN=$(printf '%s\n' "$LAST" | awk -F'\t' '{print $4}'); PCT=$(printf '%s\n' "$LAST" | awk -F'\t' '{print $7}')
  [ -n "$PCT" ] || { echo "-- 解析快照失败，停止" | tee -a "$LOG"; break; }
  if awk -v p="$PCT" -v s="$STOP_PCT" 'BEGIN { exit !(p >= s) }'; then echo "-- used_pct=$PCT ≥ $STOP_PCT（安全线），停写" | tee -a "$LOG"; break; fi
  if [ "$BEGIN" != "0" ]; then echo "-- begin_lsn=$BEGIN 已前移（写入过程中已回收），停写" | tee -a "$LOG"; crossed=1; break; fi
  if awk -v p="$PCT" -v c="$CROSS_PCT" 'BEGIN { exit !(p >= c) }'; then echo "-- used_pct=$PCT ≥ $CROSS_PCT，停写，转入轮询" | tee -a "$LOG"; crossed=1; break; fi
done

if [ "$crossed" -eq 1 ]; then
  for j in $(seq 1 24); do
    sleep 5
    OUT=$(snap "P$j poll +$((j * 5))s" | q); printf '%s\n' "$OUT" | grep -v "^snap" | tee -a "$LOG"
    BEGIN=$(printf '%s\n' "$OUT" | grep "^P$j" | awk -F'\t' '{print $4}')
    if [ -n "$BEGIN" ] && [ "$BEGIN" != "0" ]; then
      echo "-- begin_lsn 前移 → 已回收；再观察 2 次" | tee -a "$LOG"
      for k in 1 2; do sleep 5; snap "Q$k after-recycle +$((k * 5))s" | q | grep -v "^snap" | tee -a "$LOG"; done
      break
    fi
  done
fi
bash sql/exp06/sh_run.sh t6e_clog_files "回收后：clog 块文件数" "$FILES" >/dev/null
cat logs/exp06/sh_t6e_clog_files.log
echo "-- t6e_recycle.sh | end=$(date '+%F %T %z')" | tee -a "$LOG"
