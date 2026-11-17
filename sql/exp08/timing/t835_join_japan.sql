-- 第 8 章 · 计时组 t835_join_japan：2.3.2 加做：外表变大——日本 80 家供应商的明细（53831 行）汇总：HASH JOIN + 全表扫描 vs NL + 连接键索引
-- A e08_lineitem 自选（HASH JOIN）；B e08_lineitem 强制 NL + idx_e08_l_suppkey（每家供应商查一次索引，再回表取 l_extendedprice）；C 金表
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t835_join_japan.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T835-A r0 e08_auto_hash */ COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /*+ LEADING(n s l) USE_NL(l) INDEX(l idx_e08_l_suppkey) */ /* T835-B r0 e08_nl_index */ COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /* T835-C r0 gold_auto */ COUNT(*), SUM(l.l_extendedprice) FROM lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /* T835-A r1 e08_auto_hash */ COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /*+ LEADING(n s l) USE_NL(l) INDEX(l idx_e08_l_suppkey) */ /* T835-B r1 e08_nl_index */ COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /* T835-C r1 gold_auto */ COUNT(*), SUM(l.l_extendedprice) FROM lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /* T835-A r2 e08_auto_hash */ COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /*+ LEADING(n s l) USE_NL(l) INDEX(l idx_e08_l_suppkey) */ /* T835-B r2 e08_nl_index */ COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /* T835-C r2 gold_auto */ COUNT(*), SUM(l.l_extendedprice) FROM lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /* T835-A r3 e08_auto_hash */ COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /*+ LEADING(n s l) USE_NL(l) INDEX(l idx_e08_l_suppkey) */ /* T835-B r3 e08_nl_index */ COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /* T835-C r3 gold_auto */ COUNT(*), SUM(l.l_extendedprice) FROM lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /* T835-A r4 e08_auto_hash */ COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /*+ LEADING(n s l) USE_NL(l) INDEX(l idx_e08_l_suppkey) */ /* T835-B r4 e08_nl_index */ COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /* T835-C r4 gold_auto */ COUNT(*), SUM(l.l_extendedprice) FROM lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /* T835-A r5 e08_auto_hash */ COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /*+ LEADING(n s l) USE_NL(l) INDEX(l idx_e08_l_suppkey) */ /* T835-B r5 e08_nl_index */ COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
SELECT /* T835-C r5 gold_auto */ COUNT(*), SUM(l.l_extendedprice) FROM lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T835', '-%')
  ORDER BY request_time;
