-- 第 8 章 · 计时组 t839_func_four_tiers：2.3.3' 补充四档：e08_orders 2019 年 3 月（3824 行，1.27%）的 COUNT + SUM(o_totalprice)
-- ①函数条件：A 自选（全表）/ B 强制全表 / H 强制日期索引（索引全扫描 + 回表）；②区间改写：C 字符串字面量 / D DATE 字面量；③函数索引：E (YEAR) / F (YEAR, MONTH) 强制；④生成列：G 自选
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t839_func_four_tiers.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T839-A r0 func_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /*+ FULL(e08_orders) */ /* T839-B r0 func_full */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-C r0 range_str_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01';
SELECT /* T839-D r0 range_date_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= DATE '2019-03-01' AND o_orderdate < DATE '2019-04-01';
SELECT /*+ INDEX(e08_orders idx_e08_o_year) */ /* T839-E r0 fnidx_year */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /*+ INDEX(e08_orders idx_e08_o_ym_fn) */ /* T839-F r0 fnidx_year_month */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-G r0 gencol_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_year = 2019 AND o_month = 3;
SELECT /*+ INDEX(e08_orders idx_e08_o_orderdate) */ /* T839-H r0 func_dateidx_full */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-A r1 func_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /*+ FULL(e08_orders) */ /* T839-B r1 func_full */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-C r1 range_str_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01';
SELECT /* T839-D r1 range_date_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= DATE '2019-03-01' AND o_orderdate < DATE '2019-04-01';
SELECT /*+ INDEX(e08_orders idx_e08_o_year) */ /* T839-E r1 fnidx_year */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /*+ INDEX(e08_orders idx_e08_o_ym_fn) */ /* T839-F r1 fnidx_year_month */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-G r1 gencol_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_year = 2019 AND o_month = 3;
SELECT /*+ INDEX(e08_orders idx_e08_o_orderdate) */ /* T839-H r1 func_dateidx_full */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-A r2 func_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /*+ FULL(e08_orders) */ /* T839-B r2 func_full */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-C r2 range_str_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01';
SELECT /* T839-D r2 range_date_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= DATE '2019-03-01' AND o_orderdate < DATE '2019-04-01';
SELECT /*+ INDEX(e08_orders idx_e08_o_year) */ /* T839-E r2 fnidx_year */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /*+ INDEX(e08_orders idx_e08_o_ym_fn) */ /* T839-F r2 fnidx_year_month */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-G r2 gencol_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_year = 2019 AND o_month = 3;
SELECT /*+ INDEX(e08_orders idx_e08_o_orderdate) */ /* T839-H r2 func_dateidx_full */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-A r3 func_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /*+ FULL(e08_orders) */ /* T839-B r3 func_full */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-C r3 range_str_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01';
SELECT /* T839-D r3 range_date_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= DATE '2019-03-01' AND o_orderdate < DATE '2019-04-01';
SELECT /*+ INDEX(e08_orders idx_e08_o_year) */ /* T839-E r3 fnidx_year */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /*+ INDEX(e08_orders idx_e08_o_ym_fn) */ /* T839-F r3 fnidx_year_month */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-G r3 gencol_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_year = 2019 AND o_month = 3;
SELECT /*+ INDEX(e08_orders idx_e08_o_orderdate) */ /* T839-H r3 func_dateidx_full */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-A r4 func_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /*+ FULL(e08_orders) */ /* T839-B r4 func_full */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-C r4 range_str_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01';
SELECT /* T839-D r4 range_date_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= DATE '2019-03-01' AND o_orderdate < DATE '2019-04-01';
SELECT /*+ INDEX(e08_orders idx_e08_o_year) */ /* T839-E r4 fnidx_year */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /*+ INDEX(e08_orders idx_e08_o_ym_fn) */ /* T839-F r4 fnidx_year_month */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-G r4 gencol_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_year = 2019 AND o_month = 3;
SELECT /*+ INDEX(e08_orders idx_e08_o_orderdate) */ /* T839-H r4 func_dateidx_full */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-A r5 func_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /*+ FULL(e08_orders) */ /* T839-B r5 func_full */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-C r5 range_str_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01';
SELECT /* T839-D r5 range_date_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= DATE '2019-03-01' AND o_orderdate < DATE '2019-04-01';
SELECT /*+ INDEX(e08_orders idx_e08_o_year) */ /* T839-E r5 fnidx_year */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /*+ INDEX(e08_orders idx_e08_o_ym_fn) */ /* T839-F r5 fnidx_year_month */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
SELECT /* T839-G r5 gencol_auto */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_year = 2019 AND o_month = 3;
SELECT /*+ INDEX(e08_orders idx_e08_o_orderdate) */ /* T839-H r5 func_dateidx_full */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T839', '-%')
  ORDER BY request_time;
