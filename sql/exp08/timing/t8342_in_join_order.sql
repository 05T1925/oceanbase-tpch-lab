-- 第 8 章 · 计时组 t8342_in_join_order：2.3.4 复核：T8341 中 E（IN）73 ms vs F（JOIN）7.3 ms，计划缓存中的计划完全相同（t234c）——是否是执行顺序（紧跟在 D 的 SUBPLAN FILTER 之后）造成的
-- 去掉 D；先 JOIN 后 IN，再各重复一次（A、C 是 JOIN，B、D 是 IN；C、D 的语句文本多一个空格，生成独立的计划缓存条目）
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t8342_in_join_order.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T8342-A r0 supp1002_join */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8342-B r0 supp1002_in */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8342-C r0 supp1002_join2 */ COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8342-D r0 supp1002_in2 */ COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8342-A r1 supp1002_join */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8342-B r1 supp1002_in */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8342-C r1 supp1002_join2 */ COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8342-D r1 supp1002_in2 */ COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8342-A r2 supp1002_join */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8342-B r2 supp1002_in */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8342-C r2 supp1002_join2 */ COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8342-D r2 supp1002_in2 */ COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8342-A r3 supp1002_join */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8342-B r3 supp1002_in */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8342-C r3 supp1002_join2 */ COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8342-D r3 supp1002_in2 */ COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8342-A r4 supp1002_join */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8342-B r4 supp1002_in */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8342-C r4 supp1002_join2 */ COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8342-D r4 supp1002_in2 */ COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8342-A r5 supp1002_join */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8342-B r5 supp1002_in */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8342-C r5 supp1002_join2 */ COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8342-D r5 supp1002_in2 */ COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T8342', '-%')
  ORDER BY request_time;
