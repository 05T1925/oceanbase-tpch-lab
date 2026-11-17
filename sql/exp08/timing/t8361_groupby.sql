-- 第 8 章 · 计时组 t8361_groupby：2.3.6 按 l_suppkey 分组求平均价格（2000 组，包成 COUNT + 校验和）：无索引 / 单列索引 / 复合覆盖索引；HASH vs MERGE GROUP BY
-- A 金表自选（全表 + HASH）；B 副本 FULL（HASH）；C 副本 FULL + NO_USE_HASH_AGGREGATION（排序 + MERGE）；D 复合覆盖索引自选（MERGE）；E 复合覆盖索引 + USE_HASH_AGGREGATION。强制单列索引的两档每次约 1 分钟，单独放在 T8362（首次合在一组时超出工具时限被中断，日志改名为 *.incomplete.superseded.log 保留）
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t8361_groupby.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T8361-A r0 gold_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-B r0 e08_full_hash */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-C r0 e08_full_sort_merge */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) NO_USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-D r0 e08_composite_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-E r0 e08_composite_hash */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_supp_price) USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-A r1 gold_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-B r1 e08_full_hash */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-C r1 e08_full_sort_merge */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) NO_USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-D r1 e08_composite_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-E r1 e08_composite_hash */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_supp_price) USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-A r2 gold_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-B r2 e08_full_hash */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-C r2 e08_full_sort_merge */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) NO_USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-D r2 e08_composite_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-E r2 e08_composite_hash */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_supp_price) USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-A r3 gold_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-B r3 e08_full_hash */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-C r3 e08_full_sort_merge */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) NO_USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-D r3 e08_composite_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-E r3 e08_composite_hash */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_supp_price) USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-A r4 gold_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-B r4 e08_full_hash */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-C r4 e08_full_sort_merge */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) NO_USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-D r4 e08_composite_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-E r4 e08_composite_hash */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_supp_price) USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-A r5 gold_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-B r5 e08_full_hash */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-C r5 e08_full_sort_merge */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) NO_USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-D r5 e08_composite_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8361-E r5 e08_composite_hash */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_supp_price) USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T8361', '-%')
  ORDER BY request_time;
