-- 第 3 章 · 查询 18：至少有 3 个客户的国家（国家 key、国家名）—— COUNT —— 指导书 03 §2.3.6
-- 运行：bash scripts/run_sql.sh sql/exp03/q18_nation_count.sql（ONLY_FULL_GROUP_BY 报错演示见 q18_err.sql）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 主答案：GROUP BY 写全 SELECT 中的非聚合列（预期只有 1 行：0 ALGERIA 30000）
SELECT n.n_nationkey, n.n_name, COUNT(c.c_custkey) AS customers
  FROM nation n JOIN customer c ON n.n_nationkey = c.c_nationkey
 GROUP BY n.n_nationkey, n.n_name
HAVING COUNT(c.c_custkey) >= 3;

-- ② 分布：LEFT JOIN 列出全部 25 国（24 国客户数为 0，连分组都不会出现在 ① 中）
SELECT n.n_nationkey, n.n_name, COUNT(c.c_custkey) AS customers
  FROM nation n LEFT JOIN customer c ON n.n_nationkey = c.c_nationkey
 GROUP BY n.n_nationkey, n.n_name
 ORDER BY n.n_nationkey;

-- ③ 指导书写法：GROUP BY 只写 n_nationkey，却 SELECT 了 n_name。当前 sql_mode 不含 ONLY_FULL_GROUP_BY，能跑通
SELECT @@sql_mode AS current_sql_mode;
SELECT n_nationkey, n_name FROM nation, customer
 WHERE n_nationkey = c_nationkey
 GROUP BY n_nationkey HAVING COUNT(c_custkey) >= 3;

-- ④ 这种宽松模式的风险：SELECT 一个"组内不唯一"的列也不报错，返回值取组内任意一行
SELECT n_nationkey, n_name, c_name AS arbitrary_customer, COUNT(*) AS customers FROM nation, customer
 WHERE n_nationkey = c_nationkey
 GROUP BY n_nationkey;
