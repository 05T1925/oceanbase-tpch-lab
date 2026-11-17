-- 第 3 章 · 查询 8：实际到达日期 < 预计到达日期的订单 —— JOIN … ON / NATURAL JOIN / USING —— 指导书 03 §2.3.4
--   列出：订单 key、订单总价、下单日期、供应商姓名/地址/电话（明细级：每条符合条件的明细一行）
-- 运行：bash scripts/run_sql.sh sql/exp03/q08_join.sql（USING 原列名的报错演示见 q08_err.sql）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ① 主答案（JOIN … ON）：行数（预期 133613，基线 A9）与涉及的订单数
SELECT COUNT(*) AS join_on_rows, COUNT(DISTINCT o.o_orderkey) AS distinct_orders
  FROM lineitem l
  JOIN orders   o ON l.l_orderkey = o.o_orderkey
  JOIN supplier s ON l.l_suppkey  = s.s_suppkey
 WHERE l.l_receiptdate < l.l_commitdate;

-- ② 主答案前 20 行
SELECT o.o_orderkey, o.o_totalprice, o.o_orderdate, s.s_name, s.s_address, s.s_phone
  FROM lineitem l
  JOIN orders   o ON l.l_orderkey = o.o_orderkey
  JOIN supplier s ON l.l_suppkey  = s.s_suppkey
 WHERE l.l_receiptdate < l.l_commitdate
 ORDER BY o.o_orderkey, l.l_linenumber
 LIMIT 20;

-- ③ 为什么不能直接 NATURAL JOIN：TPC-H 每列都带表前缀，三张表之间没有任何同名列
SELECT column_name, COUNT(*) AS tables_having_it
  FROM information_schema.COLUMNS
 WHERE table_schema = DATABASE() AND table_name IN ('lineitem', 'orders', 'supplier')
 GROUP BY column_name HAVING COUNT(*) > 1;

-- ④ NATURAL JOIN 在没有同名列时退化为笛卡尔积 —— 只在小表上用 COUNT 演示
SELECT COUNT(*) AS region_natural_nation FROM region NATURAL JOIN nation;      -- 5×25
SELECT COUNT(*) AS nation_natural_supplier FROM nation NATURAL JOIN supplier;  -- 25×2000
EXPLAIN SELECT COUNT(*) FROM region NATURAL JOIN nation;
--    若对三张大表 NATURAL JOIN：只看计划、绝不执行（估算行数是三表之积量级）
EXPLAIN SELECT o_orderkey FROM lineitem NATURAL JOIN orders NATURAL JOIN supplier;

-- ⑤ NATURAL JOIN 的正确用法：先用派生表把连接列改成同名，再 NATURAL JOIN（语义 = 按同名列等值连接）
SELECT COUNT(*) AS natural_join_renamed_rows
  FROM (SELECT l_orderkey AS okey, l_linenumber, l_suppkey AS skey, l_receiptdate, l_commitdate FROM lineitem) l
  NATURAL JOIN (SELECT o_orderkey AS okey, o_totalprice, o_orderdate FROM orders) o
  NATURAL JOIN (SELECT s_suppkey AS skey, s_name, s_address, s_phone FROM supplier) s
 WHERE l_receiptdate < l_commitdate;

-- ⑥ 同理 JOIN … USING（同名列）也可用
SELECT COUNT(*) AS using_renamed_rows
  FROM (SELECT l_orderkey AS okey, l_suppkey AS skey, l_receiptdate, l_commitdate FROM lineitem) l
  JOIN (SELECT o_orderkey AS okey, o_totalprice, o_orderdate FROM orders) o USING (okey)
  JOIN (SELECT s_suppkey AS skey, s_name, s_address, s_phone FROM supplier) s USING (skey)
 WHERE l_receiptdate < l_commitdate;

-- ⑦ 等价性：JOIN … ON 与 NATURAL JOIN（改名后）结果的行数 + 校验和
SELECT 'join_on' AS w, COUNT(*) AS n,
       SUM(CRC32(CONCAT_WS('|', o.o_orderkey, l.l_linenumber, o.o_totalprice, o.o_orderdate, s.s_name, s.s_address, s.s_phone))) AS crc
  FROM lineitem l JOIN orders o ON l.l_orderkey = o.o_orderkey JOIN supplier s ON l.l_suppkey = s.s_suppkey
 WHERE l.l_receiptdate < l.l_commitdate
UNION ALL
SELECT 'natural_renamed', COUNT(*),
       SUM(CRC32(CONCAT_WS('|', okey, l_linenumber, o_totalprice, o_orderdate, s_name, s_address, s_phone)))
  FROM (SELECT l_orderkey AS okey, l_linenumber, l_suppkey AS skey, l_receiptdate, l_commitdate FROM lineitem) l
  NATURAL JOIN (SELECT o_orderkey AS okey, o_totalprice, o_orderdate FROM orders) o
  NATURAL JOIN (SELECT s_suppkey AS skey, s_name, s_address, s_phone FROM supplier) s
 WHERE l_receiptdate < l_commitdate;

-- ⑧ 指导书原句（JOIN … ON 与逗号连接混写）也是正确的等值连接：行数应同为 133613
SELECT COUNT(*) AS guide_rows
  FROM lineitem t1 JOIN orders ON l_orderkey = o_orderkey, supplier
 WHERE s_suppkey = t1.l_suppkey AND t1.l_receiptdate < t1.l_commitdate;

-- ⑨ 主答案执行计划
EXPLAIN
SELECT o.o_orderkey, o.o_totalprice, o.o_orderdate, s.s_name, s.s_address, s.s_phone
  FROM lineitem l
  JOIN orders   o ON l.l_orderkey = o.o_orderkey
  JOIN supplier s ON l.l_suppkey  = s.s_suppkey
 WHERE l.l_receiptdate < l.l_commitdate;
