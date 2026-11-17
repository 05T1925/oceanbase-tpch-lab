-- 第 3 章 · 查询 29：RANK() 窗口函数 —— 按订单总价降序排名，输出订单 key 与排名 —— 指导书 03 §2.3.9
--   指导书别名写成 as ‘Rank’（中文弯引号，语法错误，见 q29_err.sql）；这里用不加引号的 rnk
-- 运行：bash scripts/run_sql.sh sql/exp03/q29_rank.sql（只读金表 orders）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 主答案：前 20 名（预期第 1 名 orderkey 209028，总价 505770.15）
SELECT o_orderkey, o_totalprice, RANK() OVER (ORDER BY o_totalprice DESC) AS rnk
  FROM orders
 ORDER BY rnk, o_orderkey
 LIMIT 20;
SELECT COUNT(*) AS ranked_rows, MAX(rnk) AS max_rank FROM (
  SELECT RANK() OVER (ORDER BY o_totalprice DESC) AS rnk FROM orders) t;

-- ② 并列时三种排名函数的差异：找出总价有并列的订单，比较 RANK / DENSE_RANK / ROW_NUMBER
SELECT o_totalprice, COUNT(*) AS orders_with_same_price
  FROM orders GROUP BY o_totalprice HAVING COUNT(*) > 1
 ORDER BY o_totalprice DESC LIMIT 5;
SELECT * FROM (
  SELECT o_orderkey, o_totalprice,
         RANK()       OVER (ORDER BY o_totalprice DESC) AS rnk,
         DENSE_RANK() OVER (ORDER BY o_totalprice DESC) AS dense_rnk,
         ROW_NUMBER() OVER (ORDER BY o_totalprice DESC, o_orderkey) AS row_num
    FROM orders) t
 WHERE o_totalprice IN (SELECT o_totalprice FROM (
          SELECT o_totalprice FROM orders GROUP BY o_totalprice HAVING COUNT(*) > 1 ORDER BY o_totalprice DESC LIMIT 1) x)
    OR row_num BETWEEN (SELECT MIN(r) - 1 FROM (
          SELECT ROW_NUMBER() OVER (ORDER BY o_totalprice DESC, o_orderkey) AS r, o_totalprice FROM orders) y
         WHERE o_totalprice = (SELECT o_totalprice FROM orders GROUP BY o_totalprice HAVING COUNT(*) > 1 ORDER BY o_totalprice DESC LIMIT 1))
       AND (SELECT MAX(r) + 1 FROM (
          SELECT ROW_NUMBER() OVER (ORDER BY o_totalprice DESC, o_orderkey) AS r, o_totalprice FROM orders) z
         WHERE o_totalprice = (SELECT o_totalprice FROM orders GROUP BY o_totalprice HAVING COUNT(*) > 1 ORDER BY o_totalprice DESC LIMIT 1))
 ORDER BY row_num;
SELECT COUNT(DISTINCT o_totalprice) AS distinct_prices, COUNT(*) AS orders,
       MAX(rnk) AS max_rank, MAX(dense_rnk) AS max_dense_rank FROM (
  SELECT o_totalprice, RANK() OVER (ORDER BY o_totalprice DESC) AS rnk, DENSE_RANK() OVER (ORDER BY o_totalprice DESC) AS dense_rnk
    FROM orders) t;

-- ③ 别名写法对照：OB 4.2.1（MySQL 5.7 语法）中 rank 不是保留字，AS rank / AS 'Rank' / AS `Rank` 都能执行（MySQL 8.0 中 RANK 为保留字，裸写 AS rank 会报错）
SELECT o_orderkey, RANK() OVER (ORDER BY o_totalprice DESC) AS rank FROM orders ORDER BY o_totalprice DESC, o_orderkey LIMIT 3;
SELECT o_orderkey, RANK() OVER (ORDER BY o_totalprice DESC) AS 'Rank' FROM orders ORDER BY o_totalprice DESC, o_orderkey LIMIT 3;
SELECT o_orderkey, RANK() OVER (ORDER BY o_totalprice DESC) AS `Rank` FROM orders ORDER BY o_totalprice DESC, o_orderkey LIMIT 3;

-- ④ 执行计划（WINDOW FUNCTION 前需按总价排序）
EXPLAIN SELECT o_orderkey, o_totalprice, RANK() OVER (ORDER BY o_totalprice DESC) AS rnk FROM orders;
