SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T5 慢 SQL 发现（OBServer 侧替代 ODP 日志；test 租户，只读金表）
--   bash scripts/run_sql.sh -f sql/exp06/t5_slow_sql_err.sql（含指导书 obproxy_error 的预期报错 1054），之后 bash sql/exp06/t5_grep.sh
--   本环境没有 obproxy（ENV.md §2、U12），obproxy_digest / stat / slow / error / limit 日志不可得。
--   ① 指导书的 SELECT SLEEP(3) + 一条真实慢查询（lineitem 全表分组）+ 一条快查询作对照
--   ② GV$OB_SQL_AUDIT 按 ELAPSED_TIME > 1 s（= trace_log_slow_query_watermark）找出慢 SQL
--   ③ 用审计拼出与 obproxy_digest.log / obproxy_stat.log / obproxy_error.log 对应的三种视图
--   首跑（logs/exp06/t5_slow_sql_err.first_run.log）的 ③-a/③-b 把 run_sql.sh -c 发出的注释行也算进去了，
--   重跑时加 query_sql NOT LIKE '--%' 过滤，并在 ③-b 前记录审计里本租户最早一条记录的时间（环形队列淘汰）。
-- ============================================================================
SET ob_query_timeout = 600000000;
SELECT SLEEP(3) AS t5_sleep;
SELECT LAST_TRACE_ID() AS tid_t5_sleep;
SELECT l_suppkey, COUNT(*) AS t5_slow, SUM(l_extendedprice * (1 - l_discount)) AS revenue
  FROM lineitem GROUP BY l_suppkey ORDER BY revenue DESC LIMIT 5;
SELECT LAST_TRACE_ID() AS tid_t5_slow;
SELECT COUNT(*) AS t5_fast FROM nation;
SELECT LAST_TRACE_ID() AS tid_t5_fast;
select obproxy_error from dual;
SELECT LAST_TRACE_ID() AS tid_t5_err;

-- ② 最近 10 分钟、本租户、执行时间超过 1 s 的语句
SELECT trace_id, USEC_TO_TIME(request_time) AS request_time_bj, elapsed_time, queue_time, get_plan_time, execute_time,
       ret_code, LEFT(query_sql, 70) AS query_sql_head
  FROM oceanbase.GV$OB_SQL_AUDIT
 WHERE tenant_id = 1002 AND elapsed_time > 1000000 AND request_time > (UNIX_TIMESTAMP() - 600) * 1000000
 ORDER BY elapsed_time DESC LIMIT 10;

-- ③-a 仿 obproxy_digest.log：打印时间, 物理库(cluster:tenant:database), 类型, SQL 命令, 结果, 错误码, SQL, 总耗时, 预执行(排队+取计划), 数据库执行, trace_id, 节点
SELECT CONCAT_WS(',', USEC_TO_TIME(request_time + elapsed_time), CONCAT('obcluster:', tenant_name, ':', db_name), 'OB_MYSQL',
                 'COM_QUERY', IF(ret_code = 0, 'success', 'failed'), IF(ret_code = 0, '', ret_code),
                 REPLACE(query_sql, ',', '%2C'), CONCAT(elapsed_time, 'us'), CONCAT(queue_time + get_plan_time, 'us'),
                 CONCAT(execute_time, 'us'), trace_id, CONCAT(svr_ip, ':', svr_port)) AS digest_like
  FROM oceanbase.GV$OB_SQL_AUDIT
 WHERE tenant_id = 1002 AND query_sql LIKE '%t5\_%' AND query_sql NOT LIKE '%GV$OB_SQL_AUDIT%' AND query_sql NOT LIKE 'SELECT LAST_TRACE_ID%'
   AND query_sql NOT LIKE '--%'
 ORDER BY request_time;

SELECT COUNT(*) AS rows_1002_user, USEC_TO_TIME(MIN(request_time)) AS oldest_bj
  FROM oceanbase.GV$OB_SQL_AUDIT WHERE tenant_id = 1002 AND is_inner_sql = 0;
-- ③-b 仿 obproxy_stat.log（每分钟一行：总数、[30ms,100ms)、[100ms,500ms)、[500ms,+∞)、总耗时）——最近 10 分钟、本租户用户 SQL
SELECT DATE_FORMAT(USEC_TO_TIME(request_time), '%Y-%m-%d %H:%i') AS minute_bj, COUNT(*) AS total,
       SUM(elapsed_time >= 30000 AND elapsed_time < 100000) AS ms30_100,
       SUM(elapsed_time >= 100000 AND elapsed_time < 500000) AS ms100_500,
       SUM(elapsed_time >= 500000) AS ms500_inf,
       SUM(ret_code <> 0) AS failed, CONCAT(SUM(elapsed_time), 'us') AS total_elapsed
  FROM oceanbase.GV$OB_SQL_AUDIT
 WHERE tenant_id = 1002 AND is_inner_sql = 0 AND query_sql NOT LIKE '--%'
   AND request_time > (UNIX_TIMESTAMP() - 600) * 1000000
 GROUP BY minute_bj ORDER BY minute_bj;

-- ③-c 仿 obproxy_error.log：最近 30 分钟本租户失败的语句
SELECT USEC_TO_TIME(request_time) AS request_time_bj, ret_code, trace_id, LEFT(query_sql, 60) AS query_sql_head
  FROM oceanbase.GV$OB_SQL_AUDIT
 WHERE tenant_id = 1002 AND ret_code <> 0 AND request_time > (UNIX_TIMESTAMP() - 1800) * 1000000
 ORDER BY request_time;
