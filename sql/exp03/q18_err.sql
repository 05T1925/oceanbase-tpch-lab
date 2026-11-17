-- 第 3 章 · 查询 18（故意报错）：会话级开启 ONLY_FULL_GROUP_BY，看不规范的 GROUP BY 是否被拒
--   只改本会话的 sql_mode，会话结束即失效，不影响 GLOBAL
-- 运行：bash scripts/run_sql.sh -f sql/exp03/q18_err.sql（-f 下退出码恒 0，以日志 ERROR 行为准）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

SELECT @@SESSION.sql_mode AS session_before, @@GLOBAL.sql_mode AS global_before;
SET SESSION sql_mode = CONCAT(@@SESSION.sql_mode, ',ONLY_FULL_GROUP_BY');
SELECT @@SESSION.sql_mode AS session_after;

-- ① 指导书写法：n_name 不在 GROUP BY 中（但 n_name 函数依赖于主键 n_nationkey——看 OB 是否识别这种依赖）
SELECT n_nationkey, n_name FROM nation, customer
 WHERE n_nationkey = c_nationkey
 GROUP BY n_nationkey HAVING COUNT(c_custkey) >= 3;

-- ② 明显不合规：c_name 在组内不唯一，既不在 GROUP BY 中也不是聚合
SELECT n_nationkey, c_name, COUNT(*) FROM nation, customer
 WHERE n_nationkey = c_nationkey
 GROUP BY n_nationkey;

-- ③ 规范写法在该模式下正常执行
SELECT n.n_nationkey, n.n_name, COUNT(c.c_custkey) AS customers
  FROM nation n JOIN customer c ON n.n_nationkey = c.c_nationkey
 GROUP BY n.n_nationkey, n.n_name HAVING COUNT(c.c_custkey) >= 3;

-- 全局值未受影响
SELECT @@GLOBAL.sql_mode AS global_after;
