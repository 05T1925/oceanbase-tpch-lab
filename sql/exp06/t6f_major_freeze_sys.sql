SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T6-⑥（可选）全量合并：sys 租户为 test 发起 MAJOR FREEZE（安全约束 5、6）
--   由 sql/exp06/t6f_major_run.sh 调用：本文件发起合并 → t6f_major_poll_sys.sql 每 10 s 轮询 → t6f_major_result.sql（test 租户）看结果。
--   发起前宿主空闲内存 1072 MB（19:40:13，> 1 GB）；e06_fill（60 MB 填充数据）已先删除以减小合并量。
--   发起前 test 租户从未做过全量合并（CDB_OB_MAJOR_COMPACTION.frozen_scn = 1，见 t0_state.log）。
-- ============================================================================
SELECT tenant_id, frozen_scn, frozen_time, global_broadcast_scn, last_scn, last_finish_time, start_time, status, is_error, info
  FROM oceanbase.CDB_OB_MAJOR_COMPACTION WHERE tenant_id = 1002;
SELECT tenant_id, ROUND(data_disk_in_use / 1048576, 1) AS data_disk_in_use_mb FROM oceanbase.GV$OB_UNITS WHERE tenant_id = 1002;
ALTER SYSTEM MAJOR FREEZE TENANT = test;
SELECT NOW(6) AS major_freeze_issued_bj;
SELECT tenant_id, frozen_scn, frozen_time, global_broadcast_scn, last_scn, start_time, status
  FROM oceanbase.CDB_OB_MAJOR_COMPACTION WHERE tenant_id = 1002;
