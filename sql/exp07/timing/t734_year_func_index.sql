-- 第 7 章 · 计时组 t734_year_func_index：T3 表达式索引：YEAR(o_orderdate) = 2019（45373 行，15.1%）的 COUNT(*)——全表 vs 函数索引
-- COUNT(*) 只需索引本身（不回表）；A 强制全表，B 强制函数索引，C 优化器自选
-- 由 sql/exp07/timing/gen_timing.py 生成；运行：bash sql/exp07/timing/run_timing.sh sql/exp07/timing/t734_year_func_index.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存：计划缓存按参数化文本（常量换成 ?、注释去掉）共享计划，否则"优化器自选"的写法会沿用
-- 别的组里同形语句按另一个常量生成的计划（t3g_plan_cache.log：t733 首轮因此沿用了 t731 的全表扫描计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /*+ FULL(e07_orders) */ /* T734-A r0 full */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /*+ INDEX(e07_orders idx_e07_year_fn) */ /* T734-B r0 fn_index */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /* T734-C r0 auto */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /*+ FULL(e07_orders) */ /* T734-A r1 full */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /*+ INDEX(e07_orders idx_e07_year_fn) */ /* T734-B r1 fn_index */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /* T734-C r1 auto */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /*+ FULL(e07_orders) */ /* T734-A r2 full */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /*+ INDEX(e07_orders idx_e07_year_fn) */ /* T734-B r2 fn_index */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /* T734-C r2 auto */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /*+ FULL(e07_orders) */ /* T734-A r3 full */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /*+ INDEX(e07_orders idx_e07_year_fn) */ /* T734-B r3 fn_index */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /* T734-C r3 auto */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /*+ FULL(e07_orders) */ /* T734-A r4 full */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /*+ INDEX(e07_orders idx_e07_year_fn) */ /* T734-B r4 fn_index */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /* T734-C r4 auto */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /*+ FULL(e07_orders) */ /* T734-A r5 full */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /*+ INDEX(e07_orders idx_e07_year_fn) */ /* T734-B r5 fn_index */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT /* T734-C r5 auto */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       elapsed_time, execute_time, return_rows, plan_type, is_hit_plan
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T734', '-%')
  ORDER BY request_time;
