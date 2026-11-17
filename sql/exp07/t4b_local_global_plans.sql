SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T4.3 · LOCAL vs GLOBAL 索引的执行计划（e07_orders_y 已收集统计信息，t4a）。看 partitions(...)、is_global_index、是否回表（is_index_back）。
-- 演示参数：客户 10（不是 3 的倍数，有 22 单：2015:5 / 2016:5 / 2017:3 / 2018:4 / 2020:4 / 2021:1，2019 年没有）。计时见 t741 / t742。
SET ob_query_timeout = 600000000;
ALTER SYSTEM FLUSH PLAN CACHE;

-- ① 不带分区键：o_custkey = 10
EXPLAIN SELECT * FROM e07_orders_y WHERE o_custkey = 10;
EXPLAIN SELECT /*+ INDEX(e07_orders_y idx_y_custkey_local) */ * FROM e07_orders_y WHERE o_custkey = 10;
EXPLAIN SELECT /*+ INDEX(e07_orders_y idx_y_custkey_global) */ * FROM e07_orders_y WHERE o_custkey = 10;
EXPLAIN SELECT /*+ FULL(e07_orders_y) */ * FROM e07_orders_y WHERE o_custkey = 10;
SELECT YEAR(o_orderdate) AS y, COUNT(*) AS n FROM e07_orders_y WHERE o_custkey = 10 GROUP BY YEAR(o_orderdate) ORDER BY y;

-- ② 带分区键：o_custkey = 10 且 2020 年（闭区间写法可裁剪到 p2020，见 t2h）
EXPLAIN SELECT * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
EXPLAIN SELECT /*+ INDEX(e07_orders_y idx_y_custkey_local) */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
EXPLAIN SELECT /*+ INDEX(e07_orders_y idx_y_custkey_global) */ * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31';
SELECT o_orderkey, o_orderdate, o_totalprice FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31' ORDER BY o_orderkey;

-- ③ LOCAL 索引 idx_y_totalprice_local 配合分区裁剪：2019 年的大额订单只查 p2019 那一个索引分区
EXPLAIN SELECT * FROM e07_orders_y WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31' AND o_totalprice > 400000;
EXPLAIN SELECT * FROM e07_orders_y WHERE o_totalprice > 400000;
SELECT (SELECT COUNT(*) FROM e07_orders_y WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31' AND o_totalprice > 400000) AS n_2019,
       (SELECT COUNT(*) FROM e07_orders_y WHERE o_totalprice > 400000) AS n_all;
