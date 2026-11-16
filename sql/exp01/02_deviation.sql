-- 第 1 章 · 数据偏离的库内确认：基线 docs/01 §2 的 A1～A10 此前是用 awk 在原始 txt 上算的，这里给出库内 SQL 证据
-- 只读查询。运行：bash scripts/run_sql.sh sql/exp01/02_deviation.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- [A4] 客户的国家分布：30000 个客户是否全部在 nation 0（ALGERIA）
SELECT c.c_nationkey, n.n_name, COUNT(*) AS customers
  FROM customer c JOIN nation n ON n.n_nationkey = c.c_nationkey
 GROUP BY c.c_nationkey, n.n_name ORDER BY c.c_nationkey;
-- [A4] 客户电话前两位（TPC-H 规则：电话国家码 = nationkey + 10）
SELECT LEFT(c_phone, 2) AS phone_prefix, COUNT(*) AS customers FROM customer GROUP BY LEFT(c_phone, 2) ORDER BY phone_prefix;
-- [A4] 对照：供应商的电话国家码是否也满足 nationkey + 10（供应商的国家分布正常，用来证明规则本身成立）
SELECT SUM(CASE WHEN CAST(LEFT(s_phone, 2) AS SIGNED) = s_nationkey + 10 THEN 1 ELSE 0 END) AS supp_phone_rule_ok,
       COUNT(*) AS suppliers, COUNT(DISTINCT s_nationkey) AS supplier_nations
  FROM supplier;

-- [A1][A2] p_name、p_type 的不同取值数与取值；[对照] 同表其他列的取值数是正常的
SELECT COUNT(DISTINCT p_name) AS n_p_name, MIN(p_name) AS p_name_value,
       COUNT(DISTINCT p_type) AS n_p_type, MIN(p_type) AS p_type_value,
       COUNT(DISTINCT p_mfgr) AS n_p_mfgr, COUNT(DISTINCT p_brand) AS n_p_brand,
       COUNT(DISTINCT p_container) AS n_p_container, COUNT(DISTINCT p_size) AS n_p_size
  FROM part;

-- [A3] l_shipinstruct 的取值数与取值；[对照] l_shipmode、l_returnflag、l_linestatus
SELECT COUNT(DISTINCT l_shipinstruct) AS n_shipinstruct, MIN(l_shipinstruct) AS shipinstruct_value,
       COUNT(DISTINCT l_shipmode) AS n_shipmode, COUNT(DISTINCT l_returnflag) AS n_returnflag,
       COUNT(DISTINCT l_linestatus) AS n_linestatus
  FROM lineitem;

-- [对照] 状态类列的实际取值（关系模式表里"含义"一栏引用）
SELECT o_orderstatus, COUNT(*) AS orders FROM orders GROUP BY o_orderstatus ORDER BY o_orderstatus;
SELECT l_returnflag, l_linestatus, COUNT(*) AS n_rows FROM lineitem GROUP BY l_returnflag, l_linestatus ORDER BY l_returnflag, l_linestatus;

-- [A5] ps_availqty 的取值范围（标准 TPC-H 为 1～9999 随机）
SELECT MIN(ps_availqty) AS min_availqty, MAX(ps_availqty) AS max_availqty,
       COUNT(DISTINCT ps_availqty) AS n_values, COUNT(*) AS partsupp_rows
  FROM partsupp;

-- [A6] o_shippriority 的取值范围；[对照] o_orderpriority 的分布
SELECT MIN(o_shippriority) AS min_shippriority, MAX(o_shippriority) AS max_shippriority,
       COUNT(DISTINCT o_shippriority) AS n_values FROM orders;
SELECT o_orderpriority, COUNT(*) AS orders FROM orders GROUP BY o_orderpriority ORDER BY o_orderpriority;

-- [A7] l_quantity 的范围与"数量 > 100"的行数（03-Q5 第二分支）
SELECT MIN(l_quantity) AS min_qty, MAX(l_quantity) AS max_qty,
       SUM(CASE WHEN l_quantity > 100 THEN 1 ELSE 0 END) AS qty_gt_100
  FROM lineitem;

-- [A8] 发货日期晚于预计到达日期（l_shipdate > l_commitdate）的行数与占比
-- [A9] 实际到达早于预计到达（l_receiptdate < l_commitdate）的行数（03-Q8）
SELECT SUM(CASE WHEN l_shipdate > l_commitdate THEN 1 ELSE 0 END) AS ship_after_commit,
       ROUND(SUM(CASE WHEN l_shipdate > l_commitdate THEN 1 ELSE 0 END) * 100 / COUNT(*), 2) AS ship_after_commit_pct,
       SUM(CASE WHEN l_receiptdate < l_commitdate THEN 1 ELSE 0 END) AS receipt_before_commit,
       SUM(CASE WHEN l_receiptdate < l_shipdate THEN 1 ELSE 0 END) AS receipt_before_ship,
       COUNT(*) AS lineitem_rows
  FROM lineitem;

-- [A10] 候选键：名称/电话是否唯一（04 候选键实验用）；p_name 不唯一（A1）
SELECT 'supplier.s_name' AS col, COUNT(DISTINCT s_name) AS n_distinct, COUNT(*) AS n_rows FROM supplier
UNION ALL SELECT 'supplier.s_phone', COUNT(DISTINCT s_phone), COUNT(*) FROM supplier
UNION ALL SELECT 'customer.c_name',  COUNT(DISTINCT c_name),  COUNT(*) FROM customer
UNION ALL SELECT 'customer.c_phone', COUNT(DISTINCT c_phone), COUNT(*) FROM customer
UNION ALL SELECT 'part.p_name',      COUNT(DISTINCT p_name),  COUNT(*) FROM part;

-- [日期] 日期被整体平移：标准 TPC-H 的订单日期为 1992-01-01～1998-08-02，这里为 2015～2021
SELECT MIN(o_orderdate) AS min_orderdate, MAX(o_orderdate) AS max_orderdate FROM orders;
SELECT MIN(l_shipdate) AS min_shipdate, MAX(l_shipdate) AS max_shipdate,
       MIN(l_commitdate) AS min_commitdate, MAX(l_commitdate) AS max_commitdate,
       MIN(l_receiptdate) AS min_receiptdate, MAX(l_receiptdate) AS max_receiptdate
  FROM lineitem;
SELECT YEAR(o_orderdate) AS yr, COUNT(*) AS orders FROM orders GROUP BY YEAR(o_orderdate) ORDER BY yr;
