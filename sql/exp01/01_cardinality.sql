-- 第 1 章 · 数据模型核验：指导书 01 §2.1/§2.2 声称的规模与基数关系，在真实数据上逐条验证
-- 只读查询，不改任何表。运行：bash scripts/run_sql.sh sql/exp01/01_cardinality.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- [C1] 8 表行数 vs 指导书 §2.1 的规模公式（SF=0.2）
SELECT 'region' AS t, COUNT(*) AS actual_rows, '5（固定）' AS guide_formula, 5 AS expected FROM region
UNION ALL SELECT 'nation',   COUNT(*), '25（固定）',            25      FROM nation
UNION ALL SELECT 'supplier', COUNT(*), 'SF*10,000',            2000    FROM supplier
UNION ALL SELECT 'part',     COUNT(*), 'SF*200,000',           40000   FROM part
UNION ALL SELECT 'partsupp', COUNT(*), 'SF*800,000',           160000  FROM partsupp
UNION ALL SELECT 'customer', COUNT(*), 'SF*150,000',           30000   FROM customer
UNION ALL SELECT 'orders',   COUNT(*), 'SF*1,500,000',         300000  FROM orders
UNION ALL SELECT 'lineitem', COUNT(*), 'SF*6,000,000（约数）', 1200000 FROM lineitem;

-- [C2] 主键取值范围 vs 指导书 §2.1（"o_orderkey 取值范围 1~SF*1500000"等）
SELECT 'o_orderkey' AS k, MIN(o_orderkey) AS min_k, MAX(o_orderkey) AS max_k, COUNT(*) AS n, 'SF*1,500,000=300000' AS guide_max FROM orders
UNION ALL SELECT 'c_custkey', MIN(c_custkey), MAX(c_custkey), COUNT(*), 'SF*150,000=30000' FROM customer
UNION ALL SELECT 's_suppkey', MIN(s_suppkey), MAX(s_suppkey), COUNT(*), 'SF*10,000=2000'   FROM supplier
UNION ALL SELECT 'p_partkey', MIN(p_partkey), MAX(p_partkey), COUNT(*), 'SF*200,000=40000' FROM part;
-- o_orderkey 是"稀疏键"：看它对 32 取模的分布（TPC-H 规范：每 32 个连续键只用 8 个）
SELECT o_orderkey % 32 AS mod32, COUNT(*) AS orders FROM orders GROUP BY o_orderkey % 32 ORDER BY mod32;

-- [C3] 每订单明细数：指导书"每笔订单有 1-7 种商品，orders:lineitem = 1:(1-7)"
SELECT MIN(n) AS min_lines, MAX(n) AS max_lines, ROUND(AVG(n), 4) AS avg_lines, COUNT(*) AS orders_with_lines
  FROM (SELECT l_orderkey, COUNT(*) AS n FROM lineitem GROUP BY l_orderkey) t;
SELECT n AS lines_per_order, COUNT(*) AS orders, ROUND(COUNT(*) * 100 / 300000, 2) AS pct
  FROM (SELECT l_orderkey, COUNT(*) AS n FROM lineitem GROUP BY l_orderkey) t
 GROUP BY n ORDER BY n;
-- 没有明细的订单数（应为 0）；linenumber 是否从 1 连续编号（max(linenumber) <> count 的订单数，应为 0）
SELECT COUNT(*) AS orders_without_lines FROM orders o
 WHERE NOT EXISTS (SELECT 1 FROM lineitem l WHERE l.l_orderkey = o.o_orderkey);
SELECT COUNT(*) AS orders_linenumber_not_contiguous
  FROM (SELECT l_orderkey, MIN(l_linenumber) AS mn, MAX(l_linenumber) AS mx, COUNT(*) AS n
          FROM lineitem GROUP BY l_orderkey) t
 WHERE mn <> 1 OR mx <> n;

-- [C4] 每零件的供应商数：指导书"每个零件有 4 个供应商，part:partsupp = 1:4"
SELECT MIN(c) AS min_suppliers, MAX(c) AS max_suppliers, COUNT(*) AS parts_in_partsupp
  FROM (SELECT ps_partkey, COUNT(*) AS c FROM partsupp GROUP BY ps_partkey) t;
SELECT COUNT(*) AS parts_without_supplier FROM part p
 WHERE NOT EXISTS (SELECT 1 FROM partsupp ps WHERE ps.ps_partkey = p.p_partkey);

-- [C5] 每供应商供应的零件数：指导书"每个供应商供应 80 种零件，supplier:partsupp = 1:80"
SELECT MIN(c) AS min_parts, MAX(c) AS max_parts, COUNT(*) AS suppliers_in_partsupp
  FROM (SELECT ps_suppkey, COUNT(*) AS c FROM partsupp GROUP BY ps_suppkey) t;
SELECT COUNT(*) AS suppliers_without_part FROM supplier s
 WHERE NOT EXISTS (SELECT 1 FROM partsupp ps WHERE ps.ps_suppkey = s.s_suppkey);

-- [C6] 每 region 的 nation 数：指导书"每个 region 有 5 个 nation"
SELECT r.r_regionkey, r.r_name, COUNT(n.n_nationkey) AS nations
  FROM region r LEFT JOIN nation n ON n.n_regionkey = r.r_regionkey
 GROUP BY r.r_regionkey, r.r_name ORDER BY r.r_regionkey;

-- [C7] 有订单的客户占比：指导书"大约 2/3 的消费者有订单"
SELECT COUNT(DISTINCT o_custkey) AS customers_with_orders,
       (SELECT COUNT(*) FROM customer) AS customers,
       ROUND(COUNT(DISTINCT o_custkey) / (SELECT COUNT(*) FROM customer), 4) AS ratio
  FROM orders;
-- 为什么恰好约 2/3：按 c_custkey % 3 分组看谁没有订单（TPC-H 规范：custkey 为 3 的倍数的客户不下单）
SELECT c.c_custkey % 3 AS custkey_mod3, COUNT(*) AS customers, COUNT(d.o_custkey) AS with_orders
  FROM customer c LEFT JOIN (SELECT DISTINCT o_custkey FROM orders) d ON d.o_custkey = c.c_custkey
 GROUP BY c.c_custkey % 3 ORDER BY custkey_mod3;
-- custkey 不是 3 的倍数却没有订单的客户（解释 19999 而非 20000）
SELECT c.c_custkey FROM customer c
 WHERE c.c_custkey % 3 <> 0
   AND NOT EXISTS (SELECT 1 FROM orders o WHERE o.o_custkey = c.c_custkey);
-- 有订单客户的订单数分布
SELECT MIN(k) AS min_orders, MAX(k) AS max_orders, ROUND(AVG(k), 2) AS avg_orders
  FROM (SELECT o_custkey, COUNT(*) AS k FROM orders GROUP BY o_custkey) t;

-- [C8] 每个 nation 的 supplier 与 customer 数：指导书"每个 nation 中 supplier:customer 约 1:15"
--      从 nation 出发 LEFT JOIN，25 国列满（没有客户的国家显示 0，而不是从结果里消失）
SELECT n.n_nationkey, n.n_name, r.r_name AS region,
       COALESCE(s.cnt, 0) AS suppliers, COALESCE(c.cnt, 0) AS customers,
       CASE WHEN COALESCE(s.cnt, 0) = 0 THEN NULL ELSE ROUND(COALESCE(c.cnt, 0) / s.cnt, 2) END AS cust_per_supp
  FROM nation n
  JOIN region r ON r.r_regionkey = n.n_regionkey
  LEFT JOIN (SELECT s_nationkey AS k, COUNT(*) AS cnt FROM supplier GROUP BY s_nationkey) s ON s.k = n.n_nationkey
  LEFT JOIN (SELECT c_nationkey AS k, COUNT(*) AS cnt FROM customer GROUP BY c_nationkey) c ON c.k = n.n_nationkey
 ORDER BY n.n_nationkey;
-- 汇总：每国供应商数范围、有客户的国家数、全局 supplier:customer
SELECT MIN(cnt) AS min_supp_per_nation, MAX(cnt) AS max_supp_per_nation, COUNT(*) AS nations_with_supplier
  FROM (SELECT s_nationkey, COUNT(*) AS cnt FROM supplier GROUP BY s_nationkey) t;
SELECT COUNT(DISTINCT c_nationkey) AS nations_with_customer,
       (SELECT COUNT(*) FROM supplier) AS suppliers, COUNT(*) AS customers,
       ROUND(COUNT(*) / (SELECT COUNT(*) FROM supplier), 2) AS global_cust_per_supp
  FROM customer;

-- [C9] lineitem 的 (partkey, suppkey) 是否都在 partsupp 中：指导书"lineitem 的 partkey 和 suppkey 均出现在 partsupp 中"
-- 该关系已由外键 fk_lineitem_partsupp 在库内强制（P1 加约束时校验过存量数据）
SELECT constraint_name, table_name, referenced_table_name FROM information_schema.REFERENTIAL_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND constraint_name = 'fk_lineitem_partsupp';
-- (a) 直接写反连接：优化器会利用上面的外键推出"结果必为空"，根本不读 partsupp（看计划里的 startup_filter([0])）
EXPLAIN SELECT COUNT(*) AS lineitem_pair_not_in_partsupp FROM lineitem l
 WHERE NOT EXISTS (SELECT 1 FROM partsupp ps WHERE ps.ps_partkey = l.l_partkey AND ps.ps_suppkey = l.l_suppkey);
SELECT COUNT(*) AS lineitem_pair_not_in_partsupp FROM lineitem l
 WHERE NOT EXISTS (SELECT 1 FROM partsupp ps WHERE ps.ps_partkey = l.l_partkey AND ps.ps_suppkey = l.l_suppkey);
-- (b) 连接键写成 "+ 0"，让优化器无法套用外键，强制真正做 120 万行的反连接 —— 结果仍为 0 才是数据层面的证据
EXPLAIN SELECT COUNT(*) AS lineitem_pair_not_in_partsupp_forced FROM lineitem l
 WHERE NOT EXISTS (SELECT 1 FROM partsupp ps WHERE ps.ps_partkey = l.l_partkey + 0 AND ps.ps_suppkey = l.l_suppkey + 0);
SELECT COUNT(*) AS lineitem_pair_not_in_partsupp_forced FROM lineitem l
 WHERE NOT EXISTS (SELECT 1 FROM partsupp ps WHERE ps.ps_partkey = l.l_partkey + 0 AND ps.ps_suppkey = l.l_suppkey + 0);
