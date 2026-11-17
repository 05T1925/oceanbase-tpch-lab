SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- T11 死锁历史（sys 租户 CDB_OB_DEADLOCK_EVENT_HISTORY，指导书 §1.2.5.12 点名的视图）—— run_sql.sh -t sys
-- 与 test 租户 DBA_OB_DEADLOCK_EVENT_HISTORY 对照：CDB_ 视图多一个 TENANT_ID 列，可看到所有租户的事件。
-- ============================================================================
SELECT tenant_id, event_id, cycle_idx, cycle_size, role, visitor, report_time, priority, SUBSTR(extra_value1, 1, 72) AS current_sql
  FROM oceanbase.CDB_OB_DEADLOCK_EVENT_HISTORY
 WHERE report_time >= DATE_SUB(UTC_TIMESTAMP(), INTERVAL 3 HOUR)
 ORDER BY report_time, cycle_idx;
SELECT tenant_id, COUNT(*) AS rows_in_history, COUNT(DISTINCT event_id) AS events FROM oceanbase.CDB_OB_DEADLOCK_EVENT_HISTORY GROUP BY tenant_id;
