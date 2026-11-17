-- 第 3 章 · 查询 25：把零件 32 的全部供应商作为零件 20 的供应商加入 e03_partsupp（DML 顺序第 2 步）—— 指导书 03 §2.3.9
--   用 NOT EXISTS 排除"零件 20 已有的供应商"，避免主键冲突；预期插入 4 行（两组供应商无重叠）
--   新行取值：ps_availqty、ps_supplycost 沿用该供应商供应零件 32 的条件（没有零件 20 的报价数据，按同一供应商既有报价作初值；
--             ps_availqty 全表本就恒为 1，A5）；ps_comment 写明来源，便于追溯
-- 运行：bash scripts/run_sql.sh sql/exp03/q25_insert_select.sql（前置：q24）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- 执行前：两个零件各自的供应商（是否重叠）、副本行数
SELECT ps_partkey, ps_suppkey, ps_availqty, ps_supplycost FROM e03_partsupp WHERE ps_partkey IN (20, 32) ORDER BY ps_partkey, ps_suppkey;
SELECT COUNT(*) AS overlap_suppliers FROM e03_partsupp a JOIN e03_partsupp b ON a.ps_suppkey = b.ps_suppkey
 WHERE a.ps_partkey = 32 AND b.ps_partkey = 20;
SELECT COUNT(*) AS rows_before, SUM(ps_partkey = 20) AS part20_rows_before FROM e03_partsupp;

-- 指导书写法 INSERT INTO t (SELECT …)（括号 + NOT IN + 字符串字面量）能否执行：放进事务后回滚，只看影响行数
START TRANSACTION;
insert into e03_partsupp(
select '20', ps_suppkey, ps_availqty, ps_supplycost, ps_comment from e03_partsupp
where ps_partkey = '32'
and ps_suppkey not in(
select ps_suppkey from e03_partsupp
where ps_partkey = '20' )
);
ROLLBACK;
SELECT COUNT(*) AS rows_after_rollback FROM e03_partsupp;

-- 主答案
INSERT INTO e03_partsupp (ps_partkey, ps_suppkey, ps_availqty, ps_supplycost, ps_comment)
SELECT 20, s.ps_suppkey, s.ps_availqty, s.ps_supplycost, 'added by Q25: supplier of part 32 now supplies part 20'
  FROM e03_partsupp s
 WHERE s.ps_partkey = 32
   AND NOT EXISTS (SELECT 1 FROM e03_partsupp t WHERE t.ps_partkey = 20 AND t.ps_suppkey = s.ps_suppkey);

-- 执行后
SELECT COUNT(*) AS rows_after, SUM(ps_partkey = 20) AS part20_rows_after FROM e03_partsupp;
SELECT ps_partkey, ps_suppkey, ps_availqty, ps_supplycost, ps_comment FROM e03_partsupp WHERE ps_partkey = 20 ORDER BY ps_suppkey;

-- 与金表按主键连接核对：副本只多出 (20, 零件 32 的 4 家供应商)；金表 160000 行在副本中全部存在且整行相同
SELECT e.ps_partkey, e.ps_suppkey FROM e03_partsupp e
  LEFT JOIN partsupp g ON e.ps_partkey = g.ps_partkey AND e.ps_suppkey = g.ps_suppkey
 WHERE g.ps_partkey IS NULL ORDER BY e.ps_suppkey;
SELECT (SELECT COUNT(*) FROM e03_partsupp e LEFT JOIN partsupp g ON e.ps_partkey = g.ps_partkey AND e.ps_suppkey = g.ps_suppkey
         WHERE g.ps_partkey IS NULL) AS rows_only_in_copy,
       (SELECT COUNT(*) FROM e03_partsupp e JOIN partsupp g32 ON g32.ps_partkey = 32 AND g32.ps_suppkey = e.ps_suppkey
          LEFT JOIN partsupp g ON e.ps_partkey = g.ps_partkey AND e.ps_suppkey = g.ps_suppkey
         WHERE g.ps_partkey IS NULL AND e.ps_partkey = 20) AS new_rows_matching_part32_suppliers,
       (SELECT COUNT(*) FROM partsupp g LEFT JOIN e03_partsupp e ON e.ps_partkey = g.ps_partkey AND e.ps_suppkey = g.ps_suppkey
         WHERE e.ps_partkey IS NULL) AS rows_only_in_gold,
       (SELECT COUNT(*) FROM partsupp g JOIN e03_partsupp e ON e.ps_partkey = g.ps_partkey AND e.ps_suppkey = g.ps_suppkey
         WHERE CONCAT_WS('|', e.ps_availqty, e.ps_supplycost, e.ps_comment) <> CONCAT_WS('|', g.ps_availqty, g.ps_supplycost, g.ps_comment)) AS common_rows_changed;
