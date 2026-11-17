-- 第 3 章 · 查询 11：客户来自 ALGERIA、下单日期 2015-01-01～2015-02-02 的订单 —— 聚集函数 —— 指导书 03 §2.3.5
-- 运行：bash scripts/run_sql.sh sql/exp03/q11_algeria_agg.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- (1) 最大 / 最小 / 平均数量（预期 50 / 1 / ≈25.4717；16659 行明细 / 4141 个订单）
SELECT MAX(l.l_quantity) AS max_qty, MIN(l.l_quantity) AS min_qty, AVG(l.l_quantity) AS avg_qty,
       COUNT(*) AS line_rows, COUNT(DISTINCT o.o_orderkey) AS orders
  FROM lineitem l
  JOIN orders   o ON l.l_orderkey  = o.o_orderkey
  JOIN customer c ON o.o_custkey   = c.c_custkey
  JOIN nation   n ON c.c_nationkey = n.n_nationkey
 WHERE n.n_name = 'ALGERIA'
   AND o.o_orderdate BETWEEN '2015-01-01' AND '2015-02-02';

-- (1') 去掉 customer / nation 连接，只按日期筛：结果完全相同 →"客户来自 ALGERIA"不过滤任何行（全部客户都在 nation 0，A4）
SELECT MAX(l.l_quantity) AS max_qty, MIN(l.l_quantity) AS min_qty, AVG(l.l_quantity) AS avg_qty,
       COUNT(*) AS line_rows, COUNT(DISTINCT o.o_orderkey) AS orders
  FROM lineitem l
  JOIN orders o ON l.l_orderkey = o.o_orderkey
 WHERE o.o_orderdate BETWEEN '2015-01-01' AND '2015-02-02';

-- (2) 具有最大数量的订单明细：用 = (SELECT MAX …同条件)，并列的全部列出
SELECT COUNT(*) AS rows_with_max_qty, COUNT(DISTINCT l.l_orderkey) AS orders_with_max_qty
  FROM lineitem l
  JOIN orders   o ON l.l_orderkey  = o.o_orderkey
  JOIN customer c ON o.o_custkey   = c.c_custkey
  JOIN nation   n ON c.c_nationkey = n.n_nationkey
 WHERE n.n_name = 'ALGERIA'
   AND o.o_orderdate BETWEEN '2015-01-01' AND '2015-02-02'
   AND l.l_quantity = (
        SELECT MAX(l2.l_quantity)
          FROM lineitem l2
          JOIN orders   o2 ON l2.l_orderkey  = o2.o_orderkey
          JOIN customer c2 ON o2.o_custkey   = c2.c_custkey
          JOIN nation   n2 ON c2.c_nationkey = n2.n_nationkey
         WHERE n2.n_name = 'ALGERIA'
           AND o2.o_orderdate BETWEEN '2015-01-01' AND '2015-02-02');
SELECT l.l_orderkey, l.l_linenumber, l.l_quantity, l.l_shipdate, o.o_orderdate
  FROM lineitem l
  JOIN orders   o ON l.l_orderkey  = o.o_orderkey
  JOIN customer c ON o.o_custkey   = c.c_custkey
  JOIN nation   n ON c.c_nationkey = n.n_nationkey
 WHERE n.n_name = 'ALGERIA'
   AND o.o_orderdate BETWEEN '2015-01-01' AND '2015-02-02'
   AND l.l_quantity = (
        SELECT MAX(l2.l_quantity)
          FROM lineitem l2
          JOIN orders   o2 ON l2.l_orderkey  = o2.o_orderkey
          JOIN customer c2 ON o2.o_custkey   = c2.c_custkey
          JOIN nation   n2 ON c2.c_nationkey = n2.n_nationkey
         WHERE n2.n_name = 'ALGERIA'
           AND o2.o_orderdate BETWEEN '2015-01-01' AND '2015-02-02')
 ORDER BY l.l_orderkey, l.l_linenumber
 LIMIT 20;

-- (2') 指导书写法 ORDER BY l_quantity DESC LIMIT 1：并列时只返回其中任意 1 行。连跑三次看返回的是哪一行
SELECT l_quantity, l_shipdate, o_orderdate, l_orderkey, l_linenumber FROM lineitem, customer, nation, orders
 WHERE lineitem.l_orderkey = orders.o_orderkey AND orders.o_custkey = customer.c_custkey
   AND customer.c_nationkey = nation.n_nationkey AND nation.n_name = 'ALGERIA'
   AND orders.o_orderdate BETWEEN '2015-01-01' AND '2015-02-02'
 ORDER BY l_quantity DESC LIMIT 1;
SELECT l_quantity, l_shipdate, o_orderdate, l_orderkey, l_linenumber FROM lineitem, customer, nation, orders
 WHERE lineitem.l_orderkey = orders.o_orderkey AND orders.o_custkey = customer.c_custkey
   AND customer.c_nationkey = nation.n_nationkey AND nation.n_name = 'ALGERIA'
   AND orders.o_orderdate BETWEEN '2015-01-01' AND '2015-02-02'
 ORDER BY l_quantity DESC LIMIT 1;
-- 换一种等价写法（只改连接顺序与日期写法），观察 LIMIT 1 返回的行是否变化
SELECT l.l_quantity, l.l_shipdate, o.o_orderdate, l.l_orderkey, l.l_linenumber
  FROM orders o JOIN lineitem l ON l.l_orderkey = o.o_orderkey
 WHERE o.o_orderdate >= '2015-01-01' AND o.o_orderdate <= '2015-02-02'
 ORDER BY l.l_quantity DESC LIMIT 1;

-- (2'') 同一条 LIMIT 1 语句只改并行度（Hint 不改变语义）：并行扫描的到达顺序不同，返回的"那一行"随之变化
SELECT /*+ PARALLEL(2) */ l.l_quantity, l.l_shipdate, o.o_orderdate, l.l_orderkey, l.l_linenumber
  FROM lineitem l JOIN orders o ON l.l_orderkey = o.o_orderkey
 WHERE o.o_orderdate BETWEEN '2015-01-01' AND '2015-02-02'
 ORDER BY l.l_quantity DESC LIMIT 1;
SELECT /*+ PARALLEL(4) */ l.l_quantity, l.l_shipdate, o.o_orderdate, l.l_orderkey, l.l_linenumber
  FROM lineitem l JOIN orders o ON l.l_orderkey = o.o_orderkey
 WHERE o.o_orderdate BETWEEN '2015-01-01' AND '2015-02-02'
 ORDER BY l.l_quantity DESC LIMIT 1;
SELECT /*+ PARALLEL(8) */ l.l_quantity, l.l_shipdate, o.o_orderdate, l.l_orderkey, l.l_linenumber
  FROM lineitem l JOIN orders o ON l.l_orderkey = o.o_orderkey
 WHERE o.o_orderdate BETWEEN '2015-01-01' AND '2015-02-02'
 ORDER BY l.l_quantity DESC LIMIT 1;

-- 执行计划（(1) 的四表连接）
EXPLAIN
SELECT MAX(l.l_quantity), MIN(l.l_quantity), AVG(l.l_quantity)
  FROM lineitem l
  JOIN orders   o ON l.l_orderkey  = o.o_orderkey
  JOIN customer c ON o.o_custkey   = c.c_custkey
  JOIN nation   n ON c.c_nationkey = n.n_nationkey
 WHERE n.n_name = 'ALGERIA'
   AND o.o_orderdate BETWEEN '2015-01-01' AND '2015-02-02';
