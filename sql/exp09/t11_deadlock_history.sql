SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation, @@time_zone, @@system_time_zone;
-- ============================================================================
-- T11 死锁历史（test 租户 oceanbase.DBA_OB_DEADLOCK_EVENT_HISTORY）—— 在 t11_deadlock_ab / _ba / _mixed 之后运行
-- 每个事件 2 行（环长 2）：role = victim / witness；visitor = {txid:…}；extra_value1 = 当时正在执行的 SQL。
-- 解读 priority：猜想 priority = 2^64 - 1 - 事务开始时刻（微秒，UTC）。下面用 DECIMAL 运算还原该时刻，
-- 与 harness 时序表里 GV$OB_TRANSACTION_SCHEDULERS.active_time（事务的 START TRANSACTION 时刻，北京时间）比对。
-- 视图里的 report_time / create_time 比北京时间早 8 小时（UTC 显示）。
-- ============================================================================
SELECT event_id, cycle_idx, cycle_size, role, visitor, object AS waiting_for_rowkey,
       report_time, create_time AS detector_create_time, priority,
       CAST(18446744073709551615 AS DECIMAL(20,0)) - CAST(priority AS DECIMAL(20,0)) AS decoded_us,
       FROM_UNIXTIME((CAST(18446744073709551615 AS DECIMAL(20,0)) - CAST(priority AS DECIMAL(20,0))) / 1000000) AS decoded_start_local,
       SUBSTR(extra_value1, 1, 72) AS current_sql
  FROM oceanbase.DBA_OB_DEADLOCK_EVENT_HISTORY
 WHERE report_time >= DATE_SUB(UTC_TIMESTAMP(), INTERVAL 3 HOUR)
 ORDER BY report_time, cycle_idx;

-- 每个事件中牺牲者是否总是"开始最晚"（decoded_start 较大 = priority 较小）
SELECT v.event_id, v.visitor AS victim, w.visitor AS witness,
       v.priority < w.priority AS victim_has_lower_priority,
       FROM_UNIXTIME((CAST(18446744073709551615 AS DECIMAL(20,0)) - CAST(v.priority AS DECIMAL(20,0))) / 1000000) AS victim_start,
       FROM_UNIXTIME((CAST(18446744073709551615 AS DECIMAL(20,0)) - CAST(w.priority AS DECIMAL(20,0))) / 1000000) AS witness_start
  FROM oceanbase.DBA_OB_DEADLOCK_EVENT_HISTORY v
  JOIN oceanbase.DBA_OB_DEADLOCK_EVENT_HISTORY w ON w.event_id = v.event_id AND w.role = 'witness'
 WHERE v.role = 'victim' AND v.report_time >= DATE_SUB(UTC_TIMESTAMP(), INTERVAL 3 HOUR)
 ORDER BY v.report_time;
