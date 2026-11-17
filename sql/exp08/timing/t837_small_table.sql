-- 第 8 章 · 计时组 t837_small_table：2.3.3 小表 supplier（2000 行）：主键表 vs 无主键副本（全表扫描 / 二级索引）；取整列 s_suppkey 与按 s_suppkey = 1002 点查
-- A～C 取整列（包成 COUNT + SUM）；D～F 点查。supplier 按主键组织（TABLE GET）；e08_supplier 是堆表（隐藏主键），idx_e08_s_suppkey 为二级索引
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t837_small_table.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T837-A r0 pk_all */ COUNT(*), SUM(s_suppkey) FROM supplier;
SELECT /*+ FULL(e08_supplier) */ /* T837-B r0 heap_all_full */ COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ /* T837-C r0 heap_all_index */ COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT /* T837-D r0 pk_point_get */ s_phone FROM supplier WHERE s_suppkey = 1002;
SELECT /*+ FULL(e08_supplier) */ /* T837-E r0 heap_point_full */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;
SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ /* T837-F r0 heap_point_index */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;
SELECT /* T837-A r1 pk_all */ COUNT(*), SUM(s_suppkey) FROM supplier;
SELECT /*+ FULL(e08_supplier) */ /* T837-B r1 heap_all_full */ COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ /* T837-C r1 heap_all_index */ COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT /* T837-D r1 pk_point_get */ s_phone FROM supplier WHERE s_suppkey = 1002;
SELECT /*+ FULL(e08_supplier) */ /* T837-E r1 heap_point_full */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;
SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ /* T837-F r1 heap_point_index */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;
SELECT /* T837-A r2 pk_all */ COUNT(*), SUM(s_suppkey) FROM supplier;
SELECT /*+ FULL(e08_supplier) */ /* T837-B r2 heap_all_full */ COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ /* T837-C r2 heap_all_index */ COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT /* T837-D r2 pk_point_get */ s_phone FROM supplier WHERE s_suppkey = 1002;
SELECT /*+ FULL(e08_supplier) */ /* T837-E r2 heap_point_full */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;
SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ /* T837-F r2 heap_point_index */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;
SELECT /* T837-A r3 pk_all */ COUNT(*), SUM(s_suppkey) FROM supplier;
SELECT /*+ FULL(e08_supplier) */ /* T837-B r3 heap_all_full */ COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ /* T837-C r3 heap_all_index */ COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT /* T837-D r3 pk_point_get */ s_phone FROM supplier WHERE s_suppkey = 1002;
SELECT /*+ FULL(e08_supplier) */ /* T837-E r3 heap_point_full */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;
SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ /* T837-F r3 heap_point_index */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;
SELECT /* T837-A r4 pk_all */ COUNT(*), SUM(s_suppkey) FROM supplier;
SELECT /*+ FULL(e08_supplier) */ /* T837-B r4 heap_all_full */ COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ /* T837-C r4 heap_all_index */ COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT /* T837-D r4 pk_point_get */ s_phone FROM supplier WHERE s_suppkey = 1002;
SELECT /*+ FULL(e08_supplier) */ /* T837-E r4 heap_point_full */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;
SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ /* T837-F r4 heap_point_index */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;
SELECT /* T837-A r5 pk_all */ COUNT(*), SUM(s_suppkey) FROM supplier;
SELECT /*+ FULL(e08_supplier) */ /* T837-B r5 heap_all_full */ COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ /* T837-C r5 heap_all_index */ COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT /* T837-D r5 pk_point_get */ s_phone FROM supplier WHERE s_suppkey = 1002;
SELECT /*+ FULL(e08_supplier) */ /* T837-E r5 heap_point_full */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;
SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ /* T837-F r5 heap_point_index */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T837', '-%')
  ORDER BY request_time;
