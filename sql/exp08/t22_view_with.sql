SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.2 视图 / WITH 临时视图 / 直接查询（指导书示例用 orders，本章按要求换成 customer）。
-- ① 照指导书的形式：SELECT * 的视图 / WITH，只取一列 —— 看视图是否被合并成对基表的扫描。
-- ② 任务卡要求的"不带聚合、带过滤的视图"：视图里有 c_mktsegment = 'BUILDING'，外层再加 c_acctbal > 9000；
--    合并后两个条件下推到同一个 TABLE SCAN；用 NO_MERGE 阻止合并作对照（预探结论 5：聚合视图本来就不能合并，故不用聚合视图）。
-- ③ 加做：WITH 被引用两次（TPC-H Q15 形式）→ 自动物化（TEMP TABLE TRANSFORMATION），对照 INLINE Hint 与"写两遍子查询"。
-- 计时见 sql/exp08/timing/t822_view_with.sql、t823_with_twice.sql。视图名带 e08_ 前缀，阶段末由 clean_copies.sh 删除。
SET ob_query_timeout = 600000000;

DROP VIEW IF EXISTS e08_v_customer;
DROP VIEW IF EXISTS e08_v_customer_building;
CREATE VIEW e08_v_customer AS SELECT * FROM customer;
CREATE VIEW e08_v_customer_building AS
  SELECT c_custkey, c_name, c_phone, c_acctbal, c_mktsegment FROM customer WHERE c_mktsegment = 'BUILDING';

-- ===== ① 指导书形式 =====
EXPLAIN SELECT c_custkey FROM e08_v_customer;
EXPLAIN WITH customer_temview AS (SELECT * FROM customer) SELECT c_custkey FROM customer_temview;
EXPLAIN SELECT c_custkey FROM customer;

-- ===== ② 带过滤的非聚合视图 =====
-- 结果等价：行数 + 校验和（四种写法应完全相同）
SELECT 'view' AS w, COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) AS crc FROM e08_v_customer_building WHERE c_acctbal > 9000
UNION ALL
SELECT 'with', COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone)))
  FROM (WITH v AS (SELECT c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING')
        SELECT c_name, c_phone FROM v WHERE c_acctbal > 9000) t
UNION ALL
SELECT 'direct', COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM customer WHERE c_mktsegment = 'BUILDING' AND c_acctbal > 9000;
EXPLAIN SELECT c_name, c_phone FROM e08_v_customer_building WHERE c_acctbal > 9000;
EXPLAIN WITH v AS (SELECT c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING')
        SELECT c_name, c_phone FROM v WHERE c_acctbal > 9000;
EXPLAIN SELECT c_name, c_phone FROM customer WHERE c_mktsegment = 'BUILDING' AND c_acctbal > 9000;
-- NO_MERGE 的几种写法：哪一种被识别，看 EXPLAIN EXTENDED 的 Used Hint 段与计划中是否出现 SUBPLAN SCAN
EXPLAIN EXTENDED SELECT /*+ NO_MERGE(v) */ c_name, c_phone FROM e08_v_customer_building v WHERE c_acctbal > 9000;
EXPLAIN EXTENDED SELECT /*+ NO_MERGE(@"SEL$2") */ c_name, c_phone FROM e08_v_customer_building v WHERE c_acctbal > 9000;
EXPLAIN EXTENDED SELECT c_name, c_phone
  FROM (SELECT /*+ NO_MERGE */ c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') v
 WHERE c_acctbal > 9000;
EXPLAIN EXTENDED WITH v AS (SELECT /*+ NO_MERGE */ c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING')
        SELECT c_name, c_phone FROM v WHERE c_acctbal > 9000;
EXPLAIN EXTENDED WITH v AS (SELECT /*+ MATERIALIZE */ c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING')
        SELECT c_name, c_phone FROM v WHERE c_acctbal > 9000;
-- 视图合并的 Outline：MERGE 类改写记录在 Outline Data 中
EXPLAIN OUTLINE SELECT c_name, c_phone FROM e08_v_customer_building WHERE c_acctbal > 9000;

-- ===== ③ WITH 被引用两次：2019 年第 1 季度营收最高的供应商（TPC-H Q15 形式，lineitem 全表扫描） =====
-- 三种写法结果应相同（1 行）
WITH rev AS (SELECT l_suppkey AS supplier_no, SUM(l_extendedprice * (1 - l_discount)) AS total_revenue
               FROM lineitem WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2019-04-01' GROUP BY l_suppkey)
SELECT supplier_no, total_revenue FROM rev WHERE total_revenue = (SELECT MAX(total_revenue) FROM rev);
WITH rev AS (SELECT /*+ INLINE */ l_suppkey AS supplier_no, SUM(l_extendedprice * (1 - l_discount)) AS total_revenue
               FROM lineitem WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2019-04-01' GROUP BY l_suppkey)
SELECT supplier_no, total_revenue FROM rev WHERE total_revenue = (SELECT MAX(total_revenue) FROM rev);
SELECT r.supplier_no, r.total_revenue
  FROM (SELECT l_suppkey AS supplier_no, SUM(l_extendedprice * (1 - l_discount)) AS total_revenue
          FROM lineitem WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2019-04-01' GROUP BY l_suppkey) r
 WHERE r.total_revenue = (SELECT MAX(r2.total_revenue)
                            FROM (SELECT l_suppkey AS supplier_no, SUM(l_extendedprice * (1 - l_discount)) AS total_revenue
                                    FROM lineitem WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2019-04-01' GROUP BY l_suppkey) r2);
EXPLAIN WITH rev AS (SELECT l_suppkey AS supplier_no, SUM(l_extendedprice * (1 - l_discount)) AS total_revenue
               FROM lineitem WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2019-04-01' GROUP BY l_suppkey)
SELECT supplier_no, total_revenue FROM rev WHERE total_revenue = (SELECT MAX(total_revenue) FROM rev);
EXPLAIN EXTENDED WITH rev AS (SELECT /*+ INLINE */ l_suppkey AS supplier_no, SUM(l_extendedprice * (1 - l_discount)) AS total_revenue
               FROM lineitem WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2019-04-01' GROUP BY l_suppkey)
SELECT supplier_no, total_revenue FROM rev WHERE total_revenue = (SELECT MAX(total_revenue) FROM rev);
EXPLAIN SELECT r.supplier_no, r.total_revenue
  FROM (SELECT l_suppkey AS supplier_no, SUM(l_extendedprice * (1 - l_discount)) AS total_revenue
          FROM lineitem WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2019-04-01' GROUP BY l_suppkey) r
 WHERE r.total_revenue = (SELECT MAX(r2.total_revenue)
                            FROM (SELECT l_suppkey AS supplier_no, SUM(l_extendedprice * (1 - l_discount)) AS total_revenue
                                    FROM lineitem WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2019-04-01' GROUP BY l_suppkey) r2);
SELECT COUNT(*) AS q1_2019_lines FROM lineitem WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2019-04-01';
SELECT NOW() AS t22_end;
