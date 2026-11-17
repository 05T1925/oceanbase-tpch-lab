SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 方法论 2："带 / 不带 obclient -c"对照，证明 Hint 是否到达服务端。
-- 同一个文件跑两次：
--   ① bash scripts/run_sql.sh sql/exp08/t231b_hint_c.sql            → logs/exp08/t231b_hint_c.log（-c：保留注释与 Hint）
--   ② bash sql/exp08/t231b_run_noc.sh                                → logs/exp08/t231b_hint_c.noc.log（与 run_sql.sh 相同，只是不加 -c）
-- 问题：obclient 默认 --skip-comments（obclient --help）。不加 -c 时 /*+ Hint */ 是否也被去掉？
-- 用 EXPLAIN EXTENDED 的 Used Hint 段 + 审计 query_sql 双重取证；再用一条普通注释 /* … */ 作对照。
-- 选两条"Hint 与自选不同"的语句（t231_prefix.log / T831、T832 已知）：
--   a) 覆盖查询 l_quantity = 24：自选走复合索引，FULL Hint 改为全表扫描；
--   b) 覆盖查询 l_tax = 0.02：自选全表扫描，INDEX Hint 改为索引全扫描（实测 32.88 ms vs 123.23 ms，自选反而慢）。
SET ob_query_timeout = 600000000;
EXPLAIN EXTENDED SELECT /*+ FULL(e08_lineitem) */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
EXPLAIN EXTENDED SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ COUNT(*), SUM(l_extendedprice) FROM e08_lineitem WHERE l_tax = 0.02;
-- 实际执行一次，再看服务端收到的文本
SELECT /*+ FULL(e08_lineitem) */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ COUNT(*), SUM(l_extendedprice) FROM e08_lineitem WHERE l_tax = 0.02;
-- 对照：普通注释（不是 Hint）。计时组的标记 /* T8xx-X rK … */ 就是这种注释，依赖 -c 才能进入审计
SELECT /* t231b plain comment */ COUNT(*) AS plain_comment_probe FROM e08_lineitem WHERE l_quantity = 24;
SELECT plan_id, is_hit_plan, elapsed_time, SUBSTR(query_sql, 1, 90) AS query_sql_head
  FROM oceanbase.GV$OB_SQL_AUDIT
 WHERE sid = CONNECTION_ID()
   AND (query_sql LIKE 'SELECT%COUNT(*), SUM(l_%FROM e08_lineitem WHERE%' OR query_sql LIKE 'SELECT%plain_comment_probe%')
 ORDER BY request_time;
SELECT NOW() AS t231b_end;
