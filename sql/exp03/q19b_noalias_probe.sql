-- 第 3 章 · 查询 19（探针）：指导书原句——FROM 中的派生表没有别名
--   MySQL 对此报 ERROR 1248 (42000) "Every derived table must have its own alias"（MySQL 错误码 ER_DERIVED_MUST_HAVE_ALIAS）；
--   本探针看 OB 4.2.1.7 的 MySQL 模式是否同样报错。
--   首次按 *_err.sql 用 -f 运行时 OB 未报错、直接返回 23757 行，故改为本探针（外层只取 COUNT 与前 5 行，派生表本身仍不带别名）
-- 运行：bash scripts/run_sql.sh sql/exp03/q19b_noalias_probe.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 指导书原句的派生表（无别名），外层 COUNT
select count(*) as noalias_rows from (
select ps_partkey, p_size from part, partsupp
where p_partkey = ps_partkey
group by ps_partkey, p_size having count(ps_suppkey) > 2
) where p_size > 20;

-- ② 指导书原句前 5 行（加 ORDER BY/LIMIT 只为不刷屏）
select ps_partkey from (
select ps_partkey, p_size from part, partsupp
where p_partkey = ps_partkey
group by ps_partkey, p_size having count(ps_suppkey) > 2
) where p_size > 20 order by ps_partkey limit 5;

-- ③ 加别名的规范写法：结果应相同（行数 + 校验和）
select 'no_alias' as w, count(*) as n, sum(crc32(ps_partkey)) as crc from (
select ps_partkey, p_size from part, partsupp where p_partkey = ps_partkey
group by ps_partkey, p_size having count(ps_suppkey) > 2) where p_size > 20
union all
select 'with_alias', count(*), sum(crc32(ps_partkey)) from (
select ps_partkey, p_size from part, partsupp where p_partkey = ps_partkey
group by ps_partkey, p_size having count(ps_suppkey) > 2) as tmp where tmp.p_size > 20;

-- ④ 计划：OB 给无别名派生表自动起的名字
EXPLAIN select ps_partkey from (
select ps_partkey, p_size from part, partsupp
where p_partkey = ps_partkey
group by ps_partkey, p_size having count(ps_suppkey) > 2
) where p_size > 20;
