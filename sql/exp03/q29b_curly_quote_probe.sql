-- 第 3 章 · 查询 29（探针）：指导书原句的别名 as ‘Rank’ 用的是中文弯引号（U+2018 / U+2019），会怎样？
--   首次按 *_err.sql 用 -f 运行时，OB 未报错，原句直接返回了全部 30 万行，列名显示为 ‘Rank’（该日志因体积过大未保留）。
--   原因：MySQL/OB 的"不加引号的标识符"允许 U+0080 以上的字符，弯引号不是字符串定界符，而是被当成了标识符的一部分 →
--   别名就是 4+2 个字符的 ‘Rank’（含两个弯引号），语句合法，只是列名很怪、后续引用要用反引号。
-- 运行：bash scripts/run_sql.sh sql/exp03/q29b_curly_quote_probe.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 指导书原句，只在末尾加 LIMIT 3（不改别名写法）
select O_ORDERKEY ,O_TOTALPRICE,rank() over(order by O_TOTALPRICE desc) as ‘Rank’ from ORDERS limit 3;

-- ② 证明别名里真的含弯引号：外层用反引号按"带弯引号的名字"引用它能取到；用不带弯引号的 Rank 引用则报列不存在（见 ④）
SELECT `‘Rank’` AS rank_value, CHAR_LENGTH('‘Rank’') AS alias_chars, HEX('‘') AS left_quote_utf8, HEX('’') AS right_quote_utf8
  FROM (select O_ORDERKEY ,O_TOTALPRICE,rank() over(order by O_TOTALPRICE desc) as ‘Rank’ from ORDERS) t
 ORDER BY `‘Rank’` LIMIT 3;

-- ③ 规范写法：别名用不加引号的 rnk（或反引号 `Rank`）
SELECT o_orderkey, o_totalprice, RANK() OVER (ORDER BY o_totalprice DESC) AS rnk FROM orders ORDER BY rnk LIMIT 3;
