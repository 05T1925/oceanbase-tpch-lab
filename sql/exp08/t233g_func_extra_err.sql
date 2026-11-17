SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.3' 补充（-f 运行：第②段的多表达式函数索引可能不被支持）。
-- ① t233f 中两个估行异常的来源：
--    a) 没有日期索引时，区间写法 o_orderdate >= '2019-03-01' AND < '2019-04-01' 估 142551 行（真实 3824）——
--       字符串字面量与 DATE 列比较时，过滤条件变成 cast(o_orderdate, DATETIME) >= …（E23、ENV §14），列统计用不上？
--       对照 DATE 字面量的写法与金表 orders（同样无日期索引）。
--    b) 函数条件 YEAR()=2019 AND MONTH()=3 在建函数索引前估 8 行、建后估 227 行（真实 3824）。
-- ② 多表达式的函数索引 ((YEAR(o_orderdate)), (MONTH(o_orderdate)))：能否建、能否匹配 YEAR()=… AND MONTH()=…
SET ob_query_timeout = 600000000;

-- ① a)
EXPLAIN SELECT /*+ FULL(e08_orders) */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01';
EXPLAIN SELECT /*+ FULL(e08_orders) */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= DATE '2019-03-01' AND o_orderdate < DATE '2019-04-01';
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01';
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM orders WHERE o_orderdate >= DATE '2019-03-01' AND o_orderdate < DATE '2019-04-01';
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM orders WHERE o_orderdate BETWEEN DATE '2019-03-01' AND DATE '2019-03-31';
-- ① b) 只按年、只按月
EXPLAIN SELECT /*+ FULL(e08_orders) */ COUNT(*) FROM e08_orders WHERE YEAR(o_orderdate) = 2019;
EXPLAIN SELECT /*+ FULL(e08_orders) */ COUNT(*) FROM e08_orders WHERE MONTH(o_orderdate) = 3;
EXPLAIN SELECT COUNT(*) FROM orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT SUM(YEAR(o_orderdate) = 2019) AS y2019, SUM(MONTH(o_orderdate) = 3) AS m3, SUM(YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3) AS y2019m3 FROM orders;

-- ② 多表达式函数索引
CREATE INDEX idx_e08_o_ym_fn ON e08_orders ((YEAR(o_orderdate)), (MONTH(o_orderdate)));
SHOW INDEX FROM e08_orders;
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
EXPLAIN EXTENDED SELECT /*+ INDEX(e08_orders idx_e08_o_ym_fn) */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_orders', cascade => TRUE);
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT NOW() AS t233g_end;
