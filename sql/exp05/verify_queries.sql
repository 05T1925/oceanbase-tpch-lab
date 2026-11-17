SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 5 章 · obclient 侧复核 JDBC 程序 5.2（参数化查询）与 5.7（注入对照）的结果。只读金表，任何时候都可运行。
-- 对照对象：logs/exp05/run_mysql_*.log 与 run_oceanbase_*.log 中 [5.2]、[5.7] 两节以及 SUMMARY 行。

-- [5.2] Q1：JAPAN / GERMANY 余额 > 5000 的供应商：行数、Σs_suppkey、Σs_acctbal（JDBC 端在 Java 里累加得到同样三个数）
SELECT n.n_name, COUNT(*) AS cnt, SUM(s.s_suppkey) AS sum_key, SUM(s.s_acctbal) AS sum_bal
FROM supplier s JOIN nation n ON s.s_nationkey = n.n_nationkey
WHERE n.n_name IN ('JAPAN', 'GERMANY') AND s.s_acctbal > 5000.00
GROUP BY n.n_name ORDER BY n.n_name;
SELECT s.s_suppkey, s.s_name, n.n_name, s.s_acctbal FROM supplier s JOIN nation n ON s.s_nationkey = n.n_nationkey
WHERE n.n_name = 'JAPAN' AND s.s_acctbal > 5000.00 ORDER BY s.s_acctbal DESC, s.s_suppkey LIMIT 5;

-- [5.2] Q2：客户 10 的订单数（基线 07-2.3.4 = 22）与最近 5 笔订单的明细数
SELECT COUNT(*) AS orders_of_10 FROM orders WHERE o_custkey = 10;
SELECT o.o_orderkey, o.o_orderdate, o.o_orderstatus, o.o_totalprice, COUNT(*) AS line_cnt, SUM(l.l_quantity) AS qty
FROM orders o JOIN lineitem l ON l.l_orderkey = o.o_orderkey
WHERE o.o_custkey = 10 GROUP BY o.o_orderkey, o.o_orderdate, o.o_orderstatus, o.o_totalprice
ORDER BY o.o_orderdate DESC, o.o_orderkey DESC LIMIT 5;

-- [5.2] Q3：零件 32 的 4 家供应商
SELECT ps.ps_partkey, ps.ps_suppkey, s.s_name, ps.ps_supplycost, ps.ps_availqty
FROM partsupp ps JOIN supplier s ON s.s_suppkey = ps.ps_suppkey WHERE ps.ps_partkey = 32 ORDER BY ps.ps_supplycost;

-- [5.2] DATE：订单 1 的下单日期（JDBC 各 getter 都应读到同一天）
SELECT o_orderkey, o_orderdate, CAST(o_orderdate AS CHAR) AS as_text, @@time_zone AS tz FROM orders WHERE o_orderkey = 1;

-- [5.3] 金表上同条件计数（副本在 UPDATE ② 之前与金表相同）
SELECT COUNT(*) AS building_negative, SUM(c_acctbal) AS sum_bal FROM customer WHERE c_mktsegment = 'BUILDING' AND c_acctbal < 0;

-- [5.4] 转账三个账户在金表中的初值
SELECT c_custkey, c_acctbal FROM customer WHERE c_custkey IN (2, 3, 45, 6, 7, 8, 9) ORDER BY c_custkey;

-- [5.7] 注入对照：拼接后的语句（服务端实际收到的文本）与驱动转义后的语句
SELECT COUNT(*) AS concat_rows FROM customer WHERE c_name = '' OR '1'='1';
SELECT COUNT(*) AS escaped_rows FROM customer WHERE c_name = ''' OR ''1''=''1';
SELECT COUNT(*) AS normal_rows FROM customer WHERE c_name = 'Customer#000000001';
