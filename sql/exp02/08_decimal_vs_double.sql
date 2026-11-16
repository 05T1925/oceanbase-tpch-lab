-- 第 2 章 · 实验 B：金额为什么用 DECIMAL（定点）而不用 DOUBLE（浮点）—— 对应指导书 02 §2.2.2/§2.2.3
-- 只读查询。运行：bash scripts/run_sql.sh sql/exp02/08_decimal_vs_double.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ① 小数字面量：MySQL 模式下 0.1 这类字面量本身就是 DECIMAL；转成 DOUBLE 才暴露二进制浮点误差
SELECT 0.1 + 0.2 = 0.3                                                         AS literal_decimal_eq,
       CAST(0.1 AS DECIMAL(15,2)) + CAST(0.2 AS DECIMAL(15,2)) = CAST(0.3 AS DECIMAL(15,2)) AS decimal_eq,
       CAST(0.1 AS DOUBLE) + CAST(0.2 AS DOUBLE) = CAST(0.3 AS DOUBLE)          AS double_eq,
       CAST(0.1 AS DOUBLE) + CAST(0.2 AS DOUBLE)                               AS double_sum,
       0.1e0 + 0.2e0                                                           AS float_literal_sum;

-- ② 大量求和：DECIMAL 求和应与金表基线 43494521137.78 逐位一致；DOUBLE 求和看是否出现误差
SELECT SUM(l_extendedprice)                                          AS sum_decimal,
       SUM(CAST(l_extendedprice AS DOUBLE))                          AS sum_double,
       CAST(SUM(CAST(l_extendedprice AS DOUBLE)) AS DECIMAL(30,8)) - SUM(l_extendedprice) AS double_minus_decimal
  FROM lineitem;

-- ③ 再看两个"小数值、多行"的列（折扣 0.00～0.10、税率 0.00～0.08）：0.01 这类值在二进制里都不能精确表示
SELECT SUM(l_discount)                                               AS sum_discount_decimal,
       SUM(CAST(l_discount AS DOUBLE))                               AS sum_discount_double,
       CAST(SUM(CAST(l_discount AS DOUBLE)) AS DECIMAL(30,12)) - SUM(l_discount) AS discount_diff,
       SUM(l_tax)                                                    AS sum_tax_decimal,
       SUM(CAST(l_tax AS DOUBLE))                                    AS sum_tax_double,
       CAST(SUM(CAST(l_tax AS DOUBLE)) AS DECIMAL(30,12)) - SUM(l_tax) AS tax_diff
  FROM lineitem;

-- ④ 等值判断的后果：用 DOUBLE 存金额后，"等于某个金额"的查询可能查不到
SELECT COUNT(*) AS rows_eq_decimal FROM lineitem WHERE l_discount * 3 = 0.30;
SELECT COUNT(*) AS rows_eq_double  FROM lineitem WHERE CAST(l_discount AS DOUBLE) * 3 = CAST(0.30 AS DOUBLE);

-- ⑤ 结果类型：DECIMAL 求和的结果仍是定点数（精度扩展），DOUBLE 求和是浮点
SELECT SUM(l_extendedprice) AS s FROM lineitem WHERE l_orderkey = 1;
