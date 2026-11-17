-- 第 3 章 · 查询 3（b）：正确括号写法 (A OR B) AND C，并亮出根因（全部客户都在 nation 0）
-- 运行：bash scripts/run_sql.sh sql/exp03/q03b_fixed.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 主答案：行数（预期 26915，基线 §3 03-Q3）
SELECT COUNT(*) AS fixed_rows
  FROM customer
 WHERE (c_phone LIKE '10%' OR c_mktsegment LIKE '%BUILDING%')
   AND c_phone NOT LIKE '%8';

-- ② 主答案前 20 行
SELECT c_custkey, c_name, c_phone, c_mktsegment
  FROM customer
 WHERE (c_phone LIKE '10%' OR c_mktsegment LIKE '%BUILDING%')
   AND c_phone NOT LIKE '%8'
 ORDER BY c_custkey LIMIT 20;

-- ③ 根因：customer 按国家分组只有一组（nation 0 = ALGERIA），国家码 = nationkey + 10 → 电话全以 "10" 开头
SELECT c_nationkey, COUNT(*) AS customers FROM customer GROUP BY c_nationkey;
SELECT LEFT(c_phone, 2) AS phone_prefix, COUNT(*) AS customers FROM customer GROUP BY LEFT(c_phone, 2);

-- ④ 三个原子条件各自的行数：A 恒真，所以 A OR B 恒真，结果只剩 C 决定
SELECT SUM(c_phone LIKE '10%')            AS a_phone_10,
       SUM(c_mktsegment LIKE '%BUILDING%') AS b_building,
       SUM(c_phone NOT LIKE '%8')          AS c_not_end_8,
       COUNT(*)                            AS total
  FROM customer;

-- ⑤ 'BUILDING' 与 '%BUILDING%' 在本数据上等价（c_mktsegment 是 CHAR(10)，取值只有 5 种）
SELECT c_mktsegment, COUNT(*) AS customers, SUM(c_mktsegment LIKE 'BUILDING') AS like_exact,
       SUM(c_mktsegment LIKE '%BUILDING%') AS like_contains
  FROM customer GROUP BY c_mktsegment ORDER BY c_mktsegment;
