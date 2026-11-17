SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T3.3 · 表达式索引（指导书 §2.2 "索引建立在一个函数或表达式上…只有在查询时使用与创建时相同的表达式才会起作用"）。
-- 基线 D6"函数索引不支持"已作废（E22 ⑤），这里在 e07_orders（30 万行）上留证：
--   无函数索引 → 全表扫描；建 ((YEAR(o_orderdate))) → 索引范围扫描；只匹配同一表达式；生成列 + 普通索引的等价写法。
-- 部分索引（CREATE INDEX … WHERE …）的报错见 t3e_index_mgmt_err.sql。计时见 sql/exp07/timing/t734_year_func_index.sql。
SET ob_query_timeout = 600000000;

-- ① 没有函数索引时
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;

-- ② 建函数索引（记录耗时）并收集统计信息
CREATE INDEX idx_e07_year_fn ON e07_orders ((YEAR(o_orderdate)));
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e07_orders');
SHOW CREATE TABLE e07_orders;
SHOW INDEX FROM e07_orders WHERE key_name = 'idx_e07_year_fn';
SELECT index_name, seq_in_index, column_name, expression FROM information_schema.STATISTICS
 WHERE table_schema = DATABASE() AND table_name = 'e07_orders' AND index_name = 'idx_e07_year_fn';

-- ③ 有函数索引后：同一表达式的等值 / IN / 范围条件
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) IN (2020, 2021);
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) >= 2021;
-- 需要回表的 SELECT *（命中 15.1%）：优化器是否仍选索引
EXPLAIN SELECT * FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
-- 选择度高时（2021 年且大额订单）
EXPLAIN SELECT * FROM e07_orders WHERE YEAR(o_orderdate) = 2021 AND o_totalprice > 400000;

-- ④ 只匹配同一表达式：MONTH(...)、YEAR(...) + 0、直接对日期列的范围条件都用不上它
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE MONTH(o_orderdate) = 3;
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) + 0 = 2019;
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT (SELECT COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019) AS y2019, (SELECT COUNT(*) FROM e07_orders WHERE MONTH(o_orderdate) = 3) AS m3;

-- ⑤ 生成列写法：虚拟列 o_year + 普通索引（记录耗时）
ALTER TABLE e07_orders ADD COLUMN o_year INT AS (YEAR(o_orderdate)) VIRTUAL;
CREATE INDEX idx_e07_oyear ON e07_orders (o_year);
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE o_year = 2019;
EXPLAIN SELECT /*+ INDEX(e07_orders idx_e07_oyear) */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
SELECT COUNT(*) AS n_o_year_2019 FROM e07_orders WHERE o_year = 2019;
-- 生成列与其索引用完删除（函数索引 idx_e07_year_fn 留给计时组 t734，t3e 中删除）
DROP INDEX idx_e07_oyear ON e07_orders;
ALTER TABLE e07_orders DROP COLUMN o_year;

-- ⑥ 改写成对日期列本身的范围条件 + 普通索引：字符串字面量与 DATE 字面量各看一次（t2h 中字符串字面量使列被 CAST 成 DATETIME）
CREATE INDEX idx_e07_orderdate ON e07_orders (o_orderdate);
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE o_orderdate BETWEEN DATE '2019-01-01' AND DATE '2019-12-31';
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01';
DROP INDEX idx_e07_orderdate ON e07_orders;
SHOW INDEX FROM e07_orders;
