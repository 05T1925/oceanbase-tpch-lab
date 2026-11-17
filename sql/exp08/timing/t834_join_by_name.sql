-- 第 8 章 · 计时组 t834_join_by_name：2.3.2 加做：只有连接条件（s_name = 'Supplier#000000010' → 明细，结果 1 行）——NL + 连接键索引 vs HASH JOIN + 全表扫描
-- A 金表（无索引，HASH JOIN）；B e08_lineitem 自选（NESTED-LOOP JOIN，按 s_suppkey 逐个查 idx_e08_l_suppkey）；C e08_lineitem 强制 USE_HASH + FULL
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t834_join_by_name.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT DISTINCT /* T834-A r0 gold_auto */ l.l_suppkey, s.s_phone FROM lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT DISTINCT /* T834-B r0 e08_auto_nl */ l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT /*+ LEADING(s l) USE_HASH(l) FULL(l) */ DISTINCT /* T834-C r0 e08_hash_full */ l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT DISTINCT /* T834-A r1 gold_auto */ l.l_suppkey, s.s_phone FROM lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT DISTINCT /* T834-B r1 e08_auto_nl */ l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT /*+ LEADING(s l) USE_HASH(l) FULL(l) */ DISTINCT /* T834-C r1 e08_hash_full */ l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT DISTINCT /* T834-A r2 gold_auto */ l.l_suppkey, s.s_phone FROM lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT DISTINCT /* T834-B r2 e08_auto_nl */ l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT /*+ LEADING(s l) USE_HASH(l) FULL(l) */ DISTINCT /* T834-C r2 e08_hash_full */ l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT DISTINCT /* T834-A r3 gold_auto */ l.l_suppkey, s.s_phone FROM lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT DISTINCT /* T834-B r3 e08_auto_nl */ l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT /*+ LEADING(s l) USE_HASH(l) FULL(l) */ DISTINCT /* T834-C r3 e08_hash_full */ l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT DISTINCT /* T834-A r4 gold_auto */ l.l_suppkey, s.s_phone FROM lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT DISTINCT /* T834-B r4 e08_auto_nl */ l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT /*+ LEADING(s l) USE_HASH(l) FULL(l) */ DISTINCT /* T834-C r4 e08_hash_full */ l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT DISTINCT /* T834-A r5 gold_auto */ l.l_suppkey, s.s_phone FROM lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT DISTINCT /* T834-B r5 e08_auto_nl */ l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT /*+ LEADING(s l) USE_HASH(l) FULL(l) */ DISTINCT /* T834-C r5 e08_hash_full */ l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T834', '-%')
  ORDER BY request_time;
