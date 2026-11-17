-- 第 7 章 · 计时组 t732_status_price：T3 指导书多列索引示例 o_orderstatus='O' AND o_totalprice < 10000（3071 行，1.0%）
-- 同上，COUNT(o_comment) 强制回表
-- 由 sql/exp07/timing/gen_timing.py 生成；运行：bash sql/exp07/timing/run_timing.sh sql/exp07/timing/t732_status_price.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存：计划缓存按参数化文本（常量换成 ?、注释去掉）共享计划，否则"优化器自选"的写法会沿用
-- 别的组里同形语句按另一个常量生成的计划（t3g_plan_cache.log：t733 首轮因此沿用了 t731 的全表扫描计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /*+ FULL(e07_orders) */ /* T732-A r0 full */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /*+ INDEX(e07_orders idx_e07_status_price) */ /* T732-B r0 index */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /* T732-C r0 auto */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /*+ FULL(e07_orders) */ /* T732-A r1 full */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /*+ INDEX(e07_orders idx_e07_status_price) */ /* T732-B r1 index */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /* T732-C r1 auto */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /*+ FULL(e07_orders) */ /* T732-A r2 full */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /*+ INDEX(e07_orders idx_e07_status_price) */ /* T732-B r2 index */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /* T732-C r2 auto */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /*+ FULL(e07_orders) */ /* T732-A r3 full */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /*+ INDEX(e07_orders idx_e07_status_price) */ /* T732-B r3 index */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /* T732-C r3 auto */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /*+ FULL(e07_orders) */ /* T732-A r4 full */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /*+ INDEX(e07_orders idx_e07_status_price) */ /* T732-B r4 index */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /* T732-C r4 auto */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /*+ FULL(e07_orders) */ /* T732-A r5 full */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /*+ INDEX(e07_orders idx_e07_status_price) */ /* T732-B r5 index */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
SELECT /* T732-C r5 auto */ COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       elapsed_time, execute_time, return_rows, plan_type, is_hit_plan
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T732', '-%')
  ORDER BY request_time;
