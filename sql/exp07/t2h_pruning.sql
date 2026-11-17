SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T2.4 · 分区裁剪：同一查询（2019 年订单总额，预期 6474394098.79）在
--   e07_orders_y（RANGE(YEAR(o_orderdate))）、e07_orders_yc（RANGE COLUMNS(o_orderdate)，500 行小表，只看计划）、
--   e07_orders（非分区副本，本文件新建；T3 继续使用）上的计划，看 partitions(...) 的差异；
-- 并比较四种写法：① >= '2019-01-01' AND < '2020-01-01'  ② BETWEEN '2019-01-01' AND '2019-12-31'
--                 ③ YEAR(o_orderdate) = 2019            ④ ① 用 DATE 类型字面量
-- 计时见 sql/exp07/timing/t2_pruning.sql。
SET ob_query_timeout = 600000000;
DROP TABLE IF EXISTS e07_orders;
CREATE TABLE e07_orders LIKE orders;
INSERT INTO e07_orders SELECT * FROM orders;
SHOW CREATE TABLE e07_orders;
SELECT COUNT(*) AS n, CAST(SUM(CRC32(CONCAT_WS('|', o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate,
       o_orderpriority, o_clerk, o_shippriority, o_comment))) AS CHAR) AS crc FROM e07_orders;

-- A. 按年分区表 e07_orders_y
EXPLAIN SELECT SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01';
EXPLAIN SELECT SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
EXPLAIN SELECT SUM(o_totalprice) FROM e07_orders_y WHERE YEAR(o_orderdate) = 2019;
EXPLAIN SELECT SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate >= DATE '2019-01-01' AND o_orderdate < DATE '2020-01-01';
EXPLAIN SELECT SUM(o_totalprice) FROM e07_orders_y;
SELECT '①' AS form, COUNT(*) AS n, SUM(o_totalprice) AS total FROM e07_orders_y WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01'
UNION ALL SELECT '②', COUNT(*), SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31'
UNION ALL SELECT '③', COUNT(*), SUM(o_totalprice) FROM e07_orders_y WHERE YEAR(o_orderdate) = 2019
UNION ALL SELECT '④', COUNT(*), SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate >= DATE '2019-01-01' AND o_orderdate < DATE '2020-01-01';

-- B. RANGE COLUMNS 表 e07_orders_yc（只看计划中的 partitions）
EXPLAIN SELECT SUM(o_totalprice) FROM e07_orders_yc WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01';
EXPLAIN SELECT SUM(o_totalprice) FROM e07_orders_yc WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
EXPLAIN SELECT SUM(o_totalprice) FROM e07_orders_yc WHERE YEAR(o_orderdate) = 2019;
EXPLAIN SELECT SUM(o_totalprice) FROM e07_orders_yc WHERE o_orderdate >= DATE '2019-01-01' AND o_orderdate < DATE '2020-01-01';

-- C. 非分区副本 e07_orders：只有一个分区 p0，整表扫描后过滤
EXPLAIN SELECT SUM(o_totalprice) FROM e07_orders WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01';
SELECT COUNT(*) AS n, SUM(o_totalprice) AS total FROM e07_orders WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01';

-- D. 已不需要的 RANGE COLUMNS 小表删除
DROP TABLE e07_orders_yc;
