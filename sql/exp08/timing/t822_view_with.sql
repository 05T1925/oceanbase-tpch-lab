-- 第 8 章 · 计时组 t822_view_with：2.2 带过滤的非聚合视图 / WITH / 直接查询：BUILDING 且余额 > 9000 的客户（520 行，包成行数 + 校验和）
-- A 视图（被合并）；B 视图 + NO_MERGE(@"SEL$2")（SUBPLAN SCAN）；C WITH（内联）；D 直接查询；E WITH + MATERIALIZE（临时表）
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t822_view_with.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T822-A r0 view */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM e08_v_customer_building WHERE c_acctbal > 9000;
SELECT /*+ NO_MERGE(@"SEL$2") */ /* T822-B r0 view_nomerge */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM e08_v_customer_building WHERE c_acctbal > 9000;
WITH v AS (SELECT c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') SELECT /* T822-C r0 with */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM v WHERE c_acctbal > 9000;
SELECT /* T822-D r0 direct */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM customer WHERE c_mktsegment = 'BUILDING' AND c_acctbal > 9000;
WITH v AS (SELECT /*+ MATERIALIZE */ c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') SELECT /* T822-E r0 with_materialize */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM v WHERE c_acctbal > 9000;
SELECT /* T822-A r1 view */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM e08_v_customer_building WHERE c_acctbal > 9000;
SELECT /*+ NO_MERGE(@"SEL$2") */ /* T822-B r1 view_nomerge */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM e08_v_customer_building WHERE c_acctbal > 9000;
WITH v AS (SELECT c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') SELECT /* T822-C r1 with */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM v WHERE c_acctbal > 9000;
SELECT /* T822-D r1 direct */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM customer WHERE c_mktsegment = 'BUILDING' AND c_acctbal > 9000;
WITH v AS (SELECT /*+ MATERIALIZE */ c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') SELECT /* T822-E r1 with_materialize */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM v WHERE c_acctbal > 9000;
SELECT /* T822-A r2 view */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM e08_v_customer_building WHERE c_acctbal > 9000;
SELECT /*+ NO_MERGE(@"SEL$2") */ /* T822-B r2 view_nomerge */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM e08_v_customer_building WHERE c_acctbal > 9000;
WITH v AS (SELECT c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') SELECT /* T822-C r2 with */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM v WHERE c_acctbal > 9000;
SELECT /* T822-D r2 direct */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM customer WHERE c_mktsegment = 'BUILDING' AND c_acctbal > 9000;
WITH v AS (SELECT /*+ MATERIALIZE */ c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') SELECT /* T822-E r2 with_materialize */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM v WHERE c_acctbal > 9000;
SELECT /* T822-A r3 view */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM e08_v_customer_building WHERE c_acctbal > 9000;
SELECT /*+ NO_MERGE(@"SEL$2") */ /* T822-B r3 view_nomerge */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM e08_v_customer_building WHERE c_acctbal > 9000;
WITH v AS (SELECT c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') SELECT /* T822-C r3 with */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM v WHERE c_acctbal > 9000;
SELECT /* T822-D r3 direct */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM customer WHERE c_mktsegment = 'BUILDING' AND c_acctbal > 9000;
WITH v AS (SELECT /*+ MATERIALIZE */ c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') SELECT /* T822-E r3 with_materialize */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM v WHERE c_acctbal > 9000;
SELECT /* T822-A r4 view */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM e08_v_customer_building WHERE c_acctbal > 9000;
SELECT /*+ NO_MERGE(@"SEL$2") */ /* T822-B r4 view_nomerge */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM e08_v_customer_building WHERE c_acctbal > 9000;
WITH v AS (SELECT c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') SELECT /* T822-C r4 with */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM v WHERE c_acctbal > 9000;
SELECT /* T822-D r4 direct */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM customer WHERE c_mktsegment = 'BUILDING' AND c_acctbal > 9000;
WITH v AS (SELECT /*+ MATERIALIZE */ c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') SELECT /* T822-E r4 with_materialize */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM v WHERE c_acctbal > 9000;
SELECT /* T822-A r5 view */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM e08_v_customer_building WHERE c_acctbal > 9000;
SELECT /*+ NO_MERGE(@"SEL$2") */ /* T822-B r5 view_nomerge */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM e08_v_customer_building WHERE c_acctbal > 9000;
WITH v AS (SELECT c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') SELECT /* T822-C r5 with */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM v WHERE c_acctbal > 9000;
SELECT /* T822-D r5 direct */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM customer WHERE c_mktsegment = 'BUILDING' AND c_acctbal > 9000;
WITH v AS (SELECT /*+ MATERIALIZE */ c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') SELECT /* T822-E r5 with_materialize */ COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone))) FROM v WHERE c_acctbal > 9000;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T822', '-%')
  ORDER BY request_time;
