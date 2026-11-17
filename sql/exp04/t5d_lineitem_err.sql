-- 第 4 章 · T5-2b 发货日期校验触发器的用例：合法 / 非法 INSERT、合法 / 非法 UPDATE、多行语句、存量违规行
--   预期：非法时 ERROR 1644 (45000) + 自定义消息，数据不变。INSERT 一律写列清单（lineitem 列序是 orderkey, partkey, suppkey, linenumber …）
--   新行都在订单 3001（子集里没有该订单），每条用例的主键各不相同，只可能违反日期规则
-- 运行：bash scripts/run_sql.sh -f sql/exp04/t5d_lineitem_err.sql（前置：t5d_lineitem_setup；-f：用例故意报错）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

SELECT COUNT(*) AS rows_before FROM e04_lineitem;

SELECT 'L01 valid INSERT (3001,1): ship 2020-01-02 <= commit 01-03, <= receipt 01-04' AS case_id;
INSERT INTO e04_lineitem (l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus,
                          l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment)
VALUES (3001, 1, 2, 1, 1.00, 901.00, 0.00, 0.00, 'N', 'O', '2020-01-02', '2020-01-03', '2020-01-04', 'DELIVER IN PERSON', 'TRUCK', 'l01');
SELECT 'L02 invalid INSERT (3001,2) guide example: ship 01-02 > commit 01-01 and > receipt 01-01' AS case_id;
INSERT INTO e04_lineitem (l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus,
                          l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment)
VALUES (3001, 1, 2, 2, 1.00, 901.00, 0.00, 0.00, 'N', 'O', '2020-01-02', '2020-01-01', '2020-01-01', 'DELIVER IN PERSON', 'TRUCK', 'l02');
SELECT 'L03 invalid INSERT (3001,3): ship 01-05 <= commit 01-10 but > receipt 01-04' AS case_id;
INSERT INTO e04_lineitem (l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus,
                          l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment)
VALUES (3001, 1, 2, 3, 1.00, 901.00, 0.00, 0.00, 'N', 'O', '2020-01-05', '2020-01-10', '2020-01-04', 'DELIVER IN PERSON', 'TRUCK', 'l03');
SELECT 'L04 multi-row INSERT: (3001,4) valid + (3001,5) invalid' AS case_id;
INSERT INTO e04_lineitem (l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus,
                          l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment)
VALUES (3001, 1, 2, 4, 1.00, 901.00, 0.00, 0.00, 'N', 'O', '2020-01-02', '2020-01-03', '2020-01-04', 'DELIVER IN PERSON', 'TRUCK', 'l04 valid'),
       (3001, 1, 2, 5, 1.00, 901.00, 0.00, 0.00, 'N', 'O', '2020-01-09', '2020-01-03', '2020-01-04', 'DELIVER IN PERSON', 'TRUCK', 'l04 invalid');
SELECT l_orderkey, l_linenumber, l_shipdate, l_commitdate, l_receiptdate, l_comment FROM e04_lineitem WHERE l_orderkey = 3001 ORDER BY l_linenumber;

SELECT 'L05 valid UPDATE: shipdate of (3001,1) -> 2019-12-30' AS case_id;
UPDATE e04_lineitem SET l_shipdate = '2019-12-30' WHERE l_orderkey = 3001 AND l_linenumber = 1;
SELECT 'L06 invalid UPDATE: shipdate of (3001,1) -> 2020-02-01' AS case_id;
UPDATE e04_lineitem SET l_shipdate = '2020-02-01' WHERE l_orderkey = 3001 AND l_linenumber = 1;
SELECT l_orderkey, l_linenumber, l_shipdate, l_commitdate, l_receiptdate FROM e04_lineitem WHERE l_orderkey = 3001 AND l_linenumber = 1;

-- 存量违规行：(1,1) 在金表中 shipdate > commitdate
SELECT l_orderkey, l_linenumber, l_shipdate, l_commitdate, l_receiptdate, l_comment FROM e04_lineitem WHERE l_orderkey = 1 AND l_linenumber = 1;
SELECT 'L07 legacy violating row (1,1): UPDATE l_comment only (dates untouched)' AS case_id;
UPDATE e04_lineitem SET l_comment = 'l07 comment only' WHERE l_orderkey = 1 AND l_linenumber = 1;
SELECT 'L08 legacy violating row (1,1): shift shipdate by +1 day (still invalid)' AS case_id;
UPDATE e04_lineitem SET l_shipdate = DATE_ADD(l_shipdate, INTERVAL 1 DAY) WHERE l_orderkey = 1 AND l_linenumber = 1;
SELECT 'L09 legacy violating row (1,1): move shipdate to commitdate (repair, now valid)' AS case_id;
UPDATE e04_lineitem SET l_shipdate = l_commitdate WHERE l_orderkey = 1 AND l_linenumber = 1;
SELECT l_orderkey, l_linenumber, l_shipdate, l_commitdate, l_receiptdate, l_comment FROM e04_lineitem WHERE l_orderkey = 1 AND l_linenumber = 1;

-- 多行 UPDATE：订单 3 的各行中，只有第 1 行被改成非法（发货晚于实际到达），其余行改成合法值
SELECT 'L10 multi-row UPDATE on order 3: line 1 becomes invalid, other lines valid' AS case_id;
SELECT l_orderkey, l_linenumber, l_shipdate, l_commitdate, l_receiptdate FROM e04_lineitem WHERE l_orderkey = 3 ORDER BY l_linenumber;
UPDATE e04_lineitem
   SET l_shipdate = CASE WHEN l_linenumber = 1 THEN DATE_ADD(l_receiptdate, INTERVAL 1 DAY) ELSE LEAST(l_commitdate, l_receiptdate) END
 WHERE l_orderkey = 3;
SELECT l_orderkey, l_linenumber, l_shipdate, l_commitdate, l_receiptdate FROM e04_lineitem WHERE l_orderkey = 3 ORDER BY l_linenumber;

SELECT COUNT(*) AS rows_after, SUM(l_orderkey = 3001) AS new_rows_3001 FROM e04_lineitem;
