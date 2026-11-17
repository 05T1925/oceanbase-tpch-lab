-- 第 8 章 · 计时组 t838_func_guide：2.3.3' 指导书要求(1)：ABS(A.qty - B.qty) < 20 vs 改写为 B.qty 的区间（B 侧 863635 行，72%；DISTINCT 结果 283099 个订单，包成行数 + 和）
-- A 函数写法；B 改写写法（自选：B 全表扫描）；C 改写 + 强制 B 走 idx_e08_l_quantity（指导书声称的计划）
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t838_func_guide.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T838-A r0 func_abs */ COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND ABS(A.l_quantity - B.l_quantity) < 20) t;
SELECT /* T838-B r0 rewrite_auto */ COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;
SELECT /* T838-C r0 rewrite_index */ COUNT(*), SUM(l_orderkey) FROM (SELECT /*+ LEADING(A B) USE_NL(B) INDEX(B idx_e08_l_quantity) */ DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;
SELECT /* T838-A r1 func_abs */ COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND ABS(A.l_quantity - B.l_quantity) < 20) t;
SELECT /* T838-B r1 rewrite_auto */ COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;
SELECT /* T838-C r1 rewrite_index */ COUNT(*), SUM(l_orderkey) FROM (SELECT /*+ LEADING(A B) USE_NL(B) INDEX(B idx_e08_l_quantity) */ DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;
SELECT /* T838-A r2 func_abs */ COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND ABS(A.l_quantity - B.l_quantity) < 20) t;
SELECT /* T838-B r2 rewrite_auto */ COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;
SELECT /* T838-C r2 rewrite_index */ COUNT(*), SUM(l_orderkey) FROM (SELECT /*+ LEADING(A B) USE_NL(B) INDEX(B idx_e08_l_quantity) */ DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;
SELECT /* T838-A r3 func_abs */ COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND ABS(A.l_quantity - B.l_quantity) < 20) t;
SELECT /* T838-B r3 rewrite_auto */ COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;
SELECT /* T838-C r3 rewrite_index */ COUNT(*), SUM(l_orderkey) FROM (SELECT /*+ LEADING(A B) USE_NL(B) INDEX(B idx_e08_l_quantity) */ DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;
SELECT /* T838-A r4 func_abs */ COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND ABS(A.l_quantity - B.l_quantity) < 20) t;
SELECT /* T838-B r4 rewrite_auto */ COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;
SELECT /* T838-C r4 rewrite_index */ COUNT(*), SUM(l_orderkey) FROM (SELECT /*+ LEADING(A B) USE_NL(B) INDEX(B idx_e08_l_quantity) */ DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;
SELECT /* T838-A r5 func_abs */ COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND ABS(A.l_quantity - B.l_quantity) < 20) t;
SELECT /* T838-B r5 rewrite_auto */ COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;
SELECT /* T838-C r5 rewrite_index */ COUNT(*), SUM(l_orderkey) FROM (SELECT /*+ LEADING(A B) USE_NL(B) INDEX(B idx_e08_l_quantity) */ DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T838', '-%')
  ORDER BY request_time;
