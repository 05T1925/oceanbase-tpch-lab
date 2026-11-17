-- 第 3 章 · 查询 3（a）：指导书原写法 A OR B AND C —— 指导书 03 §2.3.2 / 第 3 节示例
--   题意：(1) 电话以 '10' 开头 或 市场领域含 BUILDING，并且 (2) 电话结尾不为 '8'
--   指导书：WHERE c_phone LIKE '10%' OR c_mktsegment LIKE 'BUILDING' AND c_phone NOT LIKE '%8'
--   AND 优先级高于 OR → 实际语义是 A OR (B AND C)，"结尾不为 8"只约束了 BUILDING 分支
-- 运行：bash scripts/run_sql.sh sql/exp03/q03a_guide.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 指导书原句（照抄，只把 SELECT 列表换成 COUNT 以免刷屏；原句输出见 ③ 的前 20 行）
SELECT COUNT(*) AS guide_rows
  FROM customer
 WHERE c_phone LIKE '10%'
    OR c_mktsegment LIKE 'BUILDING'
   AND c_phone NOT LIKE '%8';

-- ② 显式加括号 A OR (B AND C)：与 ① 行数相同，证明 ① 就是这个语义
SELECT COUNT(*) AS explicit_a_or_bc
  FROM customer
 WHERE c_phone LIKE '10%' OR (c_mktsegment LIKE 'BUILDING' AND c_phone NOT LIKE '%8');

-- ③ 指导书原句前 20 行（原句 SELECT c_custkey, c_name；多列出电话便于看出"以 8 结尾"的行也被选中）
SELECT c_custkey, c_name, c_phone, c_mktsegment
  FROM customer
 WHERE c_phone LIKE '10%'
    OR c_mktsegment LIKE 'BUILDING'
   AND c_phone NOT LIKE '%8'
 ORDER BY c_custkey LIMIT 20;

-- ④ 被指导书写法"漏过"的行：电话以 8 结尾却被选中的客户数（这些行在正确写法里应被排除）
SELECT COUNT(*) AS phone_ends_with_8_but_selected
  FROM customer
 WHERE (c_phone LIKE '10%' OR c_mktsegment LIKE 'BUILDING' AND c_phone NOT LIKE '%8')
   AND c_phone LIKE '%8';
