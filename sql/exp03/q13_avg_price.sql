-- 第 3 章 · 查询 13：大小在 [7,14] 的零件的平均零售价；给出零件 key、供应成本、平均零售价，按零售价降序 —— 指导书 03 §2.3.5
--   理解："平均零售价"是这批零件整体的一个平均值（标量），再与每条零件供应记录并列输出
--   → 标量 AVG + 窗口函数 AVG(...) OVER ()；指导书按 p_partkey 分组会让"平均"退化成每个零件自己的价格
-- 运行：bash scripts/run_sql.sh sql/exp03/q13_avg_price.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 标量平均值（预期 6521 件，≈1424.7665）
SELECT COUNT(*) AS parts, AVG(p_retailprice) AS avg_retailprice FROM part WHERE p_size BETWEEN 7 AND 14;

-- ② 主答案：窗口函数把整体平均值附在每一行上（前 20 行 + 总行数）
SELECT p.p_partkey, ps.ps_suppkey, ps.ps_supplycost, p.p_retailprice,
       AVG(p.p_retailprice) OVER () AS avg_retailprice
  FROM part p JOIN partsupp ps ON ps.ps_partkey = p.p_partkey
 WHERE p.p_size BETWEEN 7 AND 14
 ORDER BY p.p_retailprice DESC, p.p_partkey, ps.ps_suppkey
 LIMIT 20;
SELECT COUNT(*) AS output_rows, AVG(p.p_retailprice) AS avg_over_join_rows
  FROM part p JOIN partsupp ps ON ps.ps_partkey = p.p_partkey
 WHERE p.p_size BETWEEN 7 AND 14;
--    连接后每个零件出现 4 次（每件恰好 4 家供应商），各零件权重相同，所以连接后再平均与 ① 相等

-- ③ 指导书写法：GROUP BY p_partkey, ps_supplycost → 每组只有一个零件，"平均零售价"= 该零件自己的零售价
SELECT COUNT(*) AS guide_groups, SUM(avgretailprice <> p_retailprice) AS groups_avg_ne_own_price
  FROM (SELECT p_partkey, ps_supplycost, AVG(p_retailprice) AS avgretailprice, MAX(p_retailprice) AS p_retailprice
          FROM part, partsupp
         WHERE part.p_partkey = partsupp.ps_partkey AND part.p_size BETWEEN 7 AND 14
         GROUP BY p_partkey, ps_supplycost) g;
SELECT p_partkey, ps_supplycost, AVG(p_retailprice) AS avgretailprice
  FROM part, partsupp
 WHERE part.p_partkey = partsupp.ps_partkey AND part.p_size BETWEEN 7 AND 14
 GROUP BY p_partkey, ps_supplycost
 ORDER BY avgretailprice DESC, p_partkey, ps_supplycost
 LIMIT 10;

-- ④ 执行计划（窗口函数算子 WINDOW FUNCTION）
EXPLAIN
SELECT p.p_partkey, ps.ps_supplycost, AVG(p.p_retailprice) OVER () AS avg_retailprice
  FROM part p JOIN partsupp ps ON ps.ps_partkey = p.p_partkey
 WHERE p.p_size BETWEEN 7 AND 14
 ORDER BY p.p_retailprice DESC;
