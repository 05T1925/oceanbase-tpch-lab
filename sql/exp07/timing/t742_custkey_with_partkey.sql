-- 第 7 章 · 计时组 t742_custkey_with_partkey：T4 带分区键的查询 o_custkey = 10 AND 2020 年（4 行）：LOCAL 索引配合分区裁剪 vs GLOBAL 索引
-- 日期写成闭区间（BETWEEN），按年分区表可裁剪到 p2020（见 t2h_pruning）
-- 由 sql/exp07/timing/gen_timing.py 生成；运行：bash sql/exp07/timing/run_timing.sh sql/exp07/timing/t742_custkey_with_partkey.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存：计划缓存按参数化文本（常量换成 ?、注释去掉）共享计划，否则"优化器自选"的写法会沿用
-- 别的组里同形语句按另一个常量生成的计划（t3g_plan_cache.log：t733 首轮因此沿用了 t731 的全表扫描计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /*+ INDEX(e07_orders_y idx_y_custkey_local) */ /* T742-A r0 local */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_global) */ /* T742-B r0 global */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ FULL(e07_orders_y) */ /* T742-C r0 full */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_local) */ /* T742-A r1 local */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_global) */ /* T742-B r1 global */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ FULL(e07_orders_y) */ /* T742-C r1 full */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_local) */ /* T742-A r2 local */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_global) */ /* T742-B r2 global */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ FULL(e07_orders_y) */ /* T742-C r2 full */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_local) */ /* T742-A r3 local */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_global) */ /* T742-B r3 global */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ FULL(e07_orders_y) */ /* T742-C r3 full */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_local) */ /* T742-A r4 local */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_global) */ /* T742-B r4 global */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ FULL(e07_orders_y) */ /* T742-C r4 full */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_local) */ /* T742-A r5 local */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_global) */ /* T742-B r5 global */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT /*+ FULL(e07_orders_y) */ /* T742-C r5 full */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       elapsed_time, execute_time, return_rows, plan_type, is_hit_plan
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T742', '-%')
  ORDER BY request_time;
