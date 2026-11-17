-- 第 8 章 · 计时组 t836_join_partkey：2.3.2(2) l_partkey = 928 → p_name（24 条明细，结果 1 行；p_name 单值，A1）：金表无索引 vs e08_lineitem 上 l_partkey 索引
-- A～C 指导书原句（DISTINCT → LIMIT 1，金表扫描到第 82217 行才遇到第一条匹配，见 t232b）；D、E 去掉 DISTINCT 包成行数 + 校验和
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t836_join_partkey.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT DISTINCT /* T836-A r0 gold_distinct */ l_partkey, p_name FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT DISTINCT /* T836-B r0 e08_distinct_auto */ l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /*+ FULL(e08_lineitem) */ DISTINCT /* T836-C r0 e08_distinct_full */ l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /* T836-D r0 gold_all */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /* T836-E r0 e08_all_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT DISTINCT /* T836-A r1 gold_distinct */ l_partkey, p_name FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT DISTINCT /* T836-B r1 e08_distinct_auto */ l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /*+ FULL(e08_lineitem) */ DISTINCT /* T836-C r1 e08_distinct_full */ l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /* T836-D r1 gold_all */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /* T836-E r1 e08_all_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT DISTINCT /* T836-A r2 gold_distinct */ l_partkey, p_name FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT DISTINCT /* T836-B r2 e08_distinct_auto */ l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /*+ FULL(e08_lineitem) */ DISTINCT /* T836-C r2 e08_distinct_full */ l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /* T836-D r2 gold_all */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /* T836-E r2 e08_all_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT DISTINCT /* T836-A r3 gold_distinct */ l_partkey, p_name FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT DISTINCT /* T836-B r3 e08_distinct_auto */ l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /*+ FULL(e08_lineitem) */ DISTINCT /* T836-C r3 e08_distinct_full */ l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /* T836-D r3 gold_all */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /* T836-E r3 e08_all_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT DISTINCT /* T836-A r4 gold_distinct */ l_partkey, p_name FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT DISTINCT /* T836-B r4 e08_distinct_auto */ l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /*+ FULL(e08_lineitem) */ DISTINCT /* T836-C r4 e08_distinct_full */ l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /* T836-D r4 gold_all */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /* T836-E r4 e08_all_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT DISTINCT /* T836-A r5 gold_distinct */ l_partkey, p_name FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT DISTINCT /* T836-B r5 e08_distinct_auto */ l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /*+ FULL(e08_lineitem) */ DISTINCT /* T836-C r5 e08_distinct_full */ l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /* T836-D r5 gold_all */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT /* T836-E r5 e08_all_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T836', '-%')
  ORDER BY request_time;
