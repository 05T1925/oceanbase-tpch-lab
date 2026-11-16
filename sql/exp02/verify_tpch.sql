-- 金表校验（每个阶段结束都要跑，结果与 ENV.md / sql/exp02/gold_baseline.tsv 比对）
-- 输出统一为 (item, value) 两列：人看日志，scripts/check_gold.sh 机读比对
-- 运行：bash scripts/run_sql.sh sql/exp02/verify_tpch.sql            → logs/exp02/verify_tpch.log
--       bash scripts/check_gold.sh                                    → 与基线逐项 diff
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- [1] 行数（基线：5 / 25 / 2000 / 40000 / 160000 / 30000 / 300000 / 1199969）
SELECT 'rows.region' AS item, CAST(COUNT(*) AS CHAR) AS value FROM region
UNION ALL SELECT 'rows.nation',   CAST(COUNT(*) AS CHAR) FROM nation
UNION ALL SELECT 'rows.supplier', CAST(COUNT(*) AS CHAR) FROM supplier
UNION ALL SELECT 'rows.part',     CAST(COUNT(*) AS CHAR) FROM part
UNION ALL SELECT 'rows.partsupp', CAST(COUNT(*) AS CHAR) FROM partsupp
UNION ALL SELECT 'rows.customer', CAST(COUNT(*) AS CHAR) FROM customer
UNION ALL SELECT 'rows.orders',   CAST(COUNT(*) AS CHAR) FROM orders
UNION ALL SELECT 'rows.lineitem', CAST(COUNT(*) AS CHAR) FROM lineitem;

-- [2] CRLF 防线：每张表最后一列以 \r 结尾的行数，必须全为 0
--     cr_probe.positive_control = 1 证明这种写法确实能识别 \r（检查不是空转）
SELECT 'cr_probe.positive_control' AS item, CAST((CONCAT('x', CHAR(13)) LIKE CONCAT('%', CHAR(13))) AS CHAR) AS value
UNION ALL SELECT 'cr.region.r_comment',    CAST(COUNT(*) AS CHAR) FROM region   WHERE r_comment  LIKE CONCAT('%', CHAR(13))
UNION ALL SELECT 'cr.nation.n_comment',    CAST(COUNT(*) AS CHAR) FROM nation   WHERE n_comment  LIKE CONCAT('%', CHAR(13))
UNION ALL SELECT 'cr.supplier.s_comment',  CAST(COUNT(*) AS CHAR) FROM supplier WHERE s_comment  LIKE CONCAT('%', CHAR(13))
UNION ALL SELECT 'cr.part.p_comment',      CAST(COUNT(*) AS CHAR) FROM part     WHERE p_comment  LIKE CONCAT('%', CHAR(13))
UNION ALL SELECT 'cr.partsupp.ps_comment', CAST(COUNT(*) AS CHAR) FROM partsupp WHERE ps_comment LIKE CONCAT('%', CHAR(13))
UNION ALL SELECT 'cr.customer.c_comment',  CAST(COUNT(*) AS CHAR) FROM customer WHERE c_comment  LIKE CONCAT('%', CHAR(13))
UNION ALL SELECT 'cr.orders.o_comment',    CAST(COUNT(*) AS CHAR) FROM orders   WHERE o_comment  LIKE CONCAT('%', CHAR(13))
UNION ALL SELECT 'cr.lineitem.l_comment',  CAST(COUNT(*) AS CHAR) FROM lineitem WHERE l_comment  LIKE CONCAT('%', CHAR(13));

-- [3] 末列实际最大长度 / 定义上限：上限恰好比实际多 1，所以带 \r 也塞得下 —— CRLF 错误会静默入库的原因
SELECT 'maxlen.region.r_comment/152'   AS item, CAST(MAX(CHAR_LENGTH(r_comment)) AS CHAR) AS value FROM region
UNION ALL SELECT 'maxlen.nation.n_comment/152',   CAST(MAX(CHAR_LENGTH(n_comment))  AS CHAR) FROM nation
UNION ALL SELECT 'maxlen.supplier.s_comment/101', CAST(MAX(CHAR_LENGTH(s_comment))  AS CHAR) FROM supplier
UNION ALL SELECT 'maxlen.part.p_comment/23',      CAST(MAX(CHAR_LENGTH(p_comment))  AS CHAR) FROM part
UNION ALL SELECT 'maxlen.partsupp.ps_comment/199',CAST(MAX(CHAR_LENGTH(ps_comment)) AS CHAR) FROM partsupp
UNION ALL SELECT 'maxlen.customer.c_comment/117', CAST(MAX(CHAR_LENGTH(c_comment))  AS CHAR) FROM customer
UNION ALL SELECT 'maxlen.orders.o_comment/79',    CAST(MAX(CHAR_LENGTH(o_comment))  AS CHAR) FROM orders
UNION ALL SELECT 'maxlen.lineitem.l_comment/44',  CAST(MAX(CHAR_LENGTH(l_comment))  AS CHAR) FROM lineitem;

-- [4] 数值/日期校验和（与宿主机 awk 在原始 txt 上算的结果交叉验证：logs/exp02/awk_checksums.log）
SELECT 'sum.lineitem.l_extendedprice' AS item, CAST(SUM(l_extendedprice) AS CHAR) AS value FROM lineitem
UNION ALL SELECT 'sum.lineitem.l_quantity',  CAST(SUM(l_quantity)    AS CHAR) FROM lineitem
UNION ALL SELECT 'min.lineitem.l_shipdate',  CAST(MIN(l_shipdate)    AS CHAR) FROM lineitem
UNION ALL SELECT 'max.lineitem.l_shipdate',  CAST(MAX(l_shipdate)    AS CHAR) FROM lineitem
UNION ALL SELECT 'sum.orders.o_totalprice',  CAST(SUM(o_totalprice)  AS CHAR) FROM orders
UNION ALL SELECT 'sum.partsupp.ps_supplycost', CAST(SUM(ps_supplycost) AS CHAR) FROM partsupp
UNION ALL SELECT 'sum.customer.c_acctbal',   CAST(SUM(c_acctbal)     AS CHAR) FROM customer
UNION ALL SELECT 'sum.supplier.s_acctbal',   CAST(SUM(s_acctbal)     AS CHAR) FROM supplier
UNION ALL SELECT 'sum.part.p_retailprice',   CAST(SUM(p_retailprice) AS CHAR) FROM part;

-- [5] 整行校验和：任何一行任何一列被 UPDATE 都会改变（库内基线，用于发现金表污染；不做 awk 交叉验证）
SELECT 'crc.region' AS item, CAST(SUM(CRC32(CONCAT_WS('|', r_regionkey, r_name, r_comment))) AS CHAR) AS value FROM region
UNION ALL SELECT 'crc.nation',   CAST(SUM(CRC32(CONCAT_WS('|', n_nationkey, n_name, n_regionkey, n_comment))) AS CHAR) FROM nation
UNION ALL SELECT 'crc.supplier', CAST(SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment))) AS CHAR) FROM supplier
UNION ALL SELECT 'crc.part',     CAST(SUM(CRC32(CONCAT_WS('|', p_partkey, p_name, p_mfgr, p_brand, p_type, p_size, p_container, p_retailprice, p_comment))) AS CHAR) FROM part
UNION ALL SELECT 'crc.partsupp', CAST(SUM(CRC32(CONCAT_WS('|', ps_partkey, ps_suppkey, ps_availqty, ps_supplycost, ps_comment))) AS CHAR) FROM partsupp
UNION ALL SELECT 'crc.customer', CAST(SUM(CRC32(CONCAT_WS('|', c_custkey, c_name, c_address, c_nationkey, c_phone, c_acctbal, c_mktsegment, c_comment))) AS CHAR) FROM customer
UNION ALL SELECT 'crc.orders',   CAST(SUM(CRC32(CONCAT_WS('|', o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate, o_orderpriority, o_clerk, o_shippriority, o_comment))) AS CHAR) FROM orders
UNION ALL SELECT 'crc.lineitem', CAST(SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) AS CHAR) FROM lineitem;

-- [6] 结构基线：金表上的列 / 主键 / 外键 / 索引 / 触发器数量（任何阶段在金表上加了东西都会变）
SELECT 'ddl.columns' AS item, CAST(COUNT(*) AS CHAR) AS value FROM information_schema.COLUMNS
 WHERE table_schema = DATABASE() AND table_name IN ('region','nation','supplier','part','partsupp','customer','orders','lineitem')
UNION ALL SELECT 'ddl.primary_keys', CAST(COUNT(*) AS CHAR) FROM information_schema.TABLE_CONSTRAINTS
 WHERE table_schema = DATABASE() AND constraint_type = 'PRIMARY KEY' AND table_name IN ('region','nation','supplier','part','partsupp','customer','orders','lineitem')
UNION ALL SELECT 'ddl.foreign_keys', CAST(COUNT(*) AS CHAR) FROM information_schema.TABLE_CONSTRAINTS
 WHERE table_schema = DATABASE() AND constraint_type = 'FOREIGN KEY' AND table_name IN ('region','nation','supplier','part','partsupp','customer','orders','lineitem')
UNION ALL SELECT 'ddl.indexes', CAST(COUNT(*) AS CHAR) FROM (SELECT DISTINCT table_name, index_name FROM information_schema.STATISTICS
 WHERE table_schema = DATABASE() AND table_name IN ('region','nation','supplier','part','partsupp','customer','orders','lineitem')) ix
UNION ALL SELECT 'ddl.triggers', CAST(COUNT(*) AS CHAR) FROM information_schema.TRIGGERS
 WHERE event_object_schema = DATABASE() AND event_object_table IN ('region','nation','supplier','part','partsupp','customer','orders','lineitem');
