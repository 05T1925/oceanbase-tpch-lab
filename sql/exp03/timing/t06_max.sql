-- 第 3 章 · 计时组 t06_max：查询 6：余额最大的供应商——EXCEPT vs NOT EXISTS vs MAX
-- 由 sql/exp03/timing/gen_timing_sql.py 生成；运行：bash sql/exp03/timing/run_timing.sh sql/exp03/timing/t06_max.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T06-A r0 except */ s_suppkey, s_name, s_acctbal FROM supplier EXCEPT SELECT t1.s_suppkey, t1.s_name, t1.s_acctbal FROM supplier t1, supplier t2 WHERE t1.s_acctbal < t2.s_acctbal;
SELECT /* T06-B r0 not_exists */ s1.s_suppkey, s1.s_name, s1.s_acctbal FROM supplier s1 WHERE NOT EXISTS (SELECT 1 FROM supplier s2 WHERE s1.s_acctbal < s2.s_acctbal);
SELECT /* T06-C r0 max */ s_suppkey, s_name, s_acctbal FROM supplier WHERE s_acctbal = (SELECT MAX(s_acctbal) FROM supplier);
SELECT /* T06-A r1 except */ s_suppkey, s_name, s_acctbal FROM supplier EXCEPT SELECT t1.s_suppkey, t1.s_name, t1.s_acctbal FROM supplier t1, supplier t2 WHERE t1.s_acctbal < t2.s_acctbal;
SELECT /* T06-B r1 not_exists */ s1.s_suppkey, s1.s_name, s1.s_acctbal FROM supplier s1 WHERE NOT EXISTS (SELECT 1 FROM supplier s2 WHERE s1.s_acctbal < s2.s_acctbal);
SELECT /* T06-C r1 max */ s_suppkey, s_name, s_acctbal FROM supplier WHERE s_acctbal = (SELECT MAX(s_acctbal) FROM supplier);
SELECT /* T06-A r2 except */ s_suppkey, s_name, s_acctbal FROM supplier EXCEPT SELECT t1.s_suppkey, t1.s_name, t1.s_acctbal FROM supplier t1, supplier t2 WHERE t1.s_acctbal < t2.s_acctbal;
SELECT /* T06-B r2 not_exists */ s1.s_suppkey, s1.s_name, s1.s_acctbal FROM supplier s1 WHERE NOT EXISTS (SELECT 1 FROM supplier s2 WHERE s1.s_acctbal < s2.s_acctbal);
SELECT /* T06-C r2 max */ s_suppkey, s_name, s_acctbal FROM supplier WHERE s_acctbal = (SELECT MAX(s_acctbal) FROM supplier);
SELECT /* T06-A r3 except */ s_suppkey, s_name, s_acctbal FROM supplier EXCEPT SELECT t1.s_suppkey, t1.s_name, t1.s_acctbal FROM supplier t1, supplier t2 WHERE t1.s_acctbal < t2.s_acctbal;
SELECT /* T06-B r3 not_exists */ s1.s_suppkey, s1.s_name, s1.s_acctbal FROM supplier s1 WHERE NOT EXISTS (SELECT 1 FROM supplier s2 WHERE s1.s_acctbal < s2.s_acctbal);
SELECT /* T06-C r3 max */ s_suppkey, s_name, s_acctbal FROM supplier WHERE s_acctbal = (SELECT MAX(s_acctbal) FROM supplier);
SELECT /* T06-A r4 except */ s_suppkey, s_name, s_acctbal FROM supplier EXCEPT SELECT t1.s_suppkey, t1.s_name, t1.s_acctbal FROM supplier t1, supplier t2 WHERE t1.s_acctbal < t2.s_acctbal;
SELECT /* T06-B r4 not_exists */ s1.s_suppkey, s1.s_name, s1.s_acctbal FROM supplier s1 WHERE NOT EXISTS (SELECT 1 FROM supplier s2 WHERE s1.s_acctbal < s2.s_acctbal);
SELECT /* T06-C r4 max */ s_suppkey, s_name, s_acctbal FROM supplier WHERE s_acctbal = (SELECT MAX(s_acctbal) FROM supplier);
SELECT /* T06-A r5 except */ s_suppkey, s_name, s_acctbal FROM supplier EXCEPT SELECT t1.s_suppkey, t1.s_name, t1.s_acctbal FROM supplier t1, supplier t2 WHERE t1.s_acctbal < t2.s_acctbal;
SELECT /* T06-B r5 not_exists */ s1.s_suppkey, s1.s_name, s1.s_acctbal FROM supplier s1 WHERE NOT EXISTS (SELECT 1 FROM supplier s2 WHERE s1.s_acctbal < s2.s_acctbal);
SELECT /* T06-C r5 max */ s_suppkey, s_name, s_acctbal FROM supplier WHERE s_acctbal = (SELECT MAX(s_acctbal) FROM supplier);

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       elapsed_time, execute_time, return_rows, plan_type, is_hit_plan
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T06', '-%')
  ORDER BY request_time;
