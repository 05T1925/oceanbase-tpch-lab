-- 第 4 章 · T4 函数依赖分析 —— 指导书 04 §2.4（只读金表 part / lineitem / supplier / customer）
--   判定 X → Y：按 X 分组，若存在 COUNT(DISTINCT Y) > 1 的组则不成立；这些组里的元组就是"导致依赖不成立的元组"
--   注意：X 若含主键/唯一键，分组查重会被优化器短路（基线 §9 E10）；本文件的 X 都不是键，⑥ 专门演示键的情形
-- 运行：bash scripts/run_sql.sh sql/exp04/t4_fd.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ===== ① 指导书指定：P_BRAND → P_MFGR（预期成立，0 违例）=====
-- ①-a 分组判定
SELECT p_brand, COUNT(DISTINCT p_mfgr) AS mfgrs FROM part GROUP BY p_brand HAVING COUNT(DISTINCT p_mfgr) > 1;
SELECT COUNT(DISTINCT p_brand) AS brands, COUNT(DISTINCT p_mfgr) AS mfgrs FROM part;
EXPLAIN SELECT p_brand FROM part GROUP BY p_brand HAVING COUNT(DISTINCT p_mfgr) > 1;
-- ①-b 指导书写法：各品牌厂商数的最大值为 1 即成立（派生表加了别名 t；指导书原句缺别名，OB 放行、MySQL 报 1248，见 ①-d）
SELECT MAX(a) AS a_mfgr FROM (SELECT COUNT(DISTINCT p_mfgr) AS a FROM part GROUP BY p_brand) t;
-- ①-c 自连接判定（找出违例元组对）：指导书 E.g. 的 SELECT 列表里 P_BRAND 未加表别名会报歧义（见 t4_err.sql），这里写成 T1.p_brand
SELECT COUNT(*) AS violating_pairs FROM part AS T1, part AS T2
 WHERE T1.p_brand = T2.p_brand AND T1.p_mfgr <> T2.p_mfgr;
--      等价且更省的写法：先对 (brand, mfgr) 去重再自连接（25 个组合而不是 4 万行）
SELECT T1.p_brand, T1.p_mfgr, T2.p_mfgr AS other_mfgr
  FROM (SELECT DISTINCT p_brand, p_mfgr FROM part) T1 JOIN (SELECT DISTINCT p_brand, p_mfgr FROM part) T2
    ON T1.p_brand = T2.p_brand AND T1.p_mfgr <> T2.p_mfgr;
-- ①-d 指导书原句（派生表无别名）在 OB 上的表现
select max(a) as a_MFGR from( select count(DISTINCT P_MFGR) as a from part group by P_BRAND );
-- ①-e 依赖成立的原因：品牌编码 Brand#MN 的 M 就是厂商号
SELECT SUM(SUBSTRING(p_brand, 7, 1) <> RIGHT(TRIM(p_mfgr), 1)) AS brand_digit_ne_mfgr_digit, MIN(p_brand) AS e1, MIN(p_mfgr) AS e2 FROM part;

-- ===== ② 成立的非平凡 FD：l_partkey → 单价 ROUND(l_extendedprice / l_quantity, 2) =====
SELECT COUNT(*) AS parts_with_multiple_unit_price FROM (
  SELECT l_partkey FROM lineitem GROUP BY l_partkey HAVING COUNT(DISTINCT ROUND(l_extendedprice / l_quantity, 2)) > 1) v;
SELECT COUNT(*) AS line_rows, SUM(ROUND(l.l_extendedprice / l.l_quantity, 2) <> p.p_retailprice) AS unit_price_ne_retailprice
  FROM lineitem l JOIN part p ON p.p_partkey = l.l_partkey;

-- ===== ③ 不成立的 FD =====
-- ③-a l_partkey → l_extendedprice（预期 40000/40000 个零件都违例）
SELECT COUNT(*) AS violating_parts, (SELECT COUNT(DISTINCT l_partkey) FROM lineitem) AS parts FROM (
  SELECT l_partkey FROM lineitem GROUP BY l_partkey HAVING COUNT(DISTINCT l_extendedprice) > 1) v;
SELECT l_partkey, COUNT(*) AS line_rows, COUNT(DISTINCT l_extendedprice) AS distinct_prices
  FROM lineitem GROUP BY l_partkey HAVING COUNT(DISTINCT l_extendedprice) > 1 ORDER BY l_partkey LIMIT 10;
--      导致不成立的元组（以零件 1 为例，自连接找出"同一零件、价格不同"的元组对，前 10 对）
SELECT T1.l_orderkey, T1.l_linenumber, T1.l_quantity, T1.l_extendedprice,
       T2.l_orderkey AS o2, T2.l_linenumber AS ln2, T2.l_quantity AS q2, T2.l_extendedprice AS price2
  FROM lineitem T1 JOIN lineitem T2 ON T1.l_partkey = T2.l_partkey AND T1.l_extendedprice < T2.l_extendedprice
 WHERE T1.l_partkey = 1
 ORDER BY T1.l_extendedprice, T2.l_extendedprice, T1.l_orderkey, T2.l_orderkey LIMIT 10;
-- ③-b s_nationkey → s_acctbal（同国供应商余额各不相同，25 国全部违例）
SELECT COUNT(*) AS violating_nations FROM (
  SELECT s_nationkey FROM supplier GROUP BY s_nationkey HAVING COUNT(DISTINCT s_acctbal) > 1) v;
SELECT s_suppkey, s_nationkey, s_acctbal FROM supplier WHERE s_nationkey = 0 ORDER BY s_acctbal LIMIT 5;

-- ===== ④ 反面例子：数据上"成立"却没有意义的 FD（右侧是常数）=====
--   全部客户都在 nation 0（A4），所以任何 X → c_nationkey 都平凡成立；不能当作业务规则
SELECT COUNT(*) AS mktsegment_to_nation_violations FROM (
  SELECT c_mktsegment FROM customer GROUP BY c_mktsegment HAVING COUNT(DISTINCT c_nationkey) > 1) v;
SELECT COUNT(DISTINCT c_nationkey) AS distinct_c_nationkey, COUNT(DISTINCT c_mktsegment) AS distinct_segments FROM customer;
--   同理 s_address 全表只有一个值 '0000000000'（新发现的单值列）：Y = s_address 时任何 X → Y 都"成立"
SELECT COUNT(DISTINCT s_address) AS distinct_s_address, MIN(s_address) AS the_only_value FROM supplier;

-- ===== ⑤ 候选键素材（键 → 全部属性）：数据上唯一的列 =====
SELECT 'supplier' AS t, COUNT(*) AS n, COUNT(DISTINCT s_name) AS d_name, COUNT(DISTINCT s_phone) AS d_phone FROM supplier
UNION ALL
SELECT 'customer', COUNT(*), COUNT(DISTINCT c_name), COUNT(DISTINCT c_phone) FROM customer
UNION ALL
SELECT 'part', COUNT(*), COUNT(DISTINCT p_name), COUNT(DISTINCT p_container) FROM part;

-- ===== ⑥ DBMS 如何对待"键 → 其余属性"这类依赖 =====
--   s_suppkey 是 supplier 的主键：按主键分组检查 s_suppkey → s_name，优化器直接判空（利用依赖做优化，E10）
EXPLAIN SELECT s_suppkey FROM supplier GROUP BY s_suppkey HAVING COUNT(DISTINCT s_name) > 1;
--   s_name 无唯一约束（金表）：同样的检查要真正分组
EXPLAIN SELECT s_name FROM supplier GROUP BY s_name HAVING COUNT(DISTINCT s_suppkey) > 1;
SELECT COUNT(*) AS name_to_suppkey_violations FROM (
  SELECT s_name FROM supplier GROUP BY s_name HAVING COUNT(DISTINCT s_suppkey) > 1) v;
