-- 第 3 章 · 查询 10：元组变量（AS 重命名）—— 折扣高于"订单 1 的第 1 行"的明细 —— 指导书 03 §2.3.4
--   题目要求用教材 3.4.1 的元组变量 as/rename：同一张 lineitem 取两个别名 T（被查的明细）与 S（基准明细）
-- 运行：bash scripts/run_sql.sh sql/exp03/q10_tuple_var.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ① 基准明细：订单 1、流水号 1 的折扣（预期 0.04）
SELECT l_orderkey, l_linenumber, l_partkey, l_discount FROM lineitem WHERE l_orderkey = 1 AND l_linenumber = 1;

-- ② 主答案（元组变量自连接）：行数（预期 655380）
SELECT COUNT(*) AS tuple_var_rows
  FROM lineitem AS T, lineitem AS S
 WHERE S.l_orderkey = 1 AND S.l_linenumber = 1
   AND T.l_discount > S.l_discount;

-- ③ 主答案前 20 行：订单 key、流水号、零件、折扣，按折扣降序
SELECT T.l_orderkey, T.l_linenumber, T.l_partkey, T.l_discount
  FROM lineitem AS T, lineitem AS S
 WHERE S.l_orderkey = 1 AND S.l_linenumber = 1
   AND T.l_discount > S.l_discount
 ORDER BY T.l_discount DESC, T.l_orderkey, T.l_linenumber
 LIMIT 20;

-- ④ 结果按折扣档分布（0.05～0.10 六档）
SELECT T.l_discount, COUNT(*) AS n
  FROM lineitem AS T, lineitem AS S
 WHERE S.l_orderkey = 1 AND S.l_linenumber = 1 AND T.l_discount > S.l_discount
 GROUP BY T.l_discount ORDER BY T.l_discount DESC;

-- ⑤ 对照：指导书的标量子查询写法（结果应等价：行数 + 校验和）
SELECT 'tuple_var' AS w, COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', T.l_orderkey, T.l_linenumber, T.l_partkey, T.l_discount))) AS crc
  FROM lineitem AS T, lineitem AS S
 WHERE S.l_orderkey = 1 AND S.l_linenumber = 1 AND T.l_discount > S.l_discount
UNION ALL
SELECT 'guide_scalar_subquery', COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_linenumber, l_partkey, l_discount)))
  FROM lineitem
 WHERE l_discount > (SELECT l_discount FROM lineitem WHERE l_orderkey = '1' AND l_linenumber = '1');

-- ⑥ 执行计划：S 侧按主键点查（TABLE GET），再与 T 做连接
EXPLAIN
SELECT T.l_orderkey, T.l_linenumber, T.l_partkey, T.l_discount
  FROM lineitem AS T, lineitem AS S
 WHERE S.l_orderkey = 1 AND S.l_linenumber = 1 AND T.l_discount > S.l_discount
 ORDER BY T.l_discount DESC;
