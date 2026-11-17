-- 第 8 章 · 计时组 t8362_groupby_single_idx：2.3.6 指导书的两个单列索引被强制使用时（2000 组）：idx_e08_l_suppkey（按分组列有序、回表 120 万次）/ idx_e08_l_extendedprice（索引全扫描 + 回表 + HASH）
-- 每次约 1 分钟；与 T8361 分开计时（同一张表、同一状态，T8361 之后立即运行）
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t8362_groupby_single_idx.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T8362-A r0 e08_idx_suppkey */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_suppkey) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8362-B r0 e08_idx_price */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_extendedprice) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8362-A r1 e08_idx_suppkey */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_suppkey) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8362-B r1 e08_idx_price */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_extendedprice) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8362-A r2 e08_idx_suppkey */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_suppkey) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8362-B r2 e08_idx_price */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_extendedprice) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8362-A r3 e08_idx_suppkey */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_suppkey) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8362-B r3 e08_idx_price */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_extendedprice) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8362-A r4 e08_idx_suppkey */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_suppkey) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8362-B r4 e08_idx_price */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_extendedprice) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8362-A r5 e08_idx_suppkey */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_suppkey) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT /* T8362-B r5 e08_idx_price */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_extendedprice) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T8362', '-%')
  ORDER BY request_time;
