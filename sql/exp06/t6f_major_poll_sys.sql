SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 6 章 · T6-⑥ 全量合并轮询（sys 租户，只读；t6f_major_run.sh 每 10 s 追加运行一次）
SELECT NOW(6) AS poll_bj, c.status, c.frozen_scn, c.last_scn, c.last_finish_time,
       p.total_tablet_count, p.unfinished_tablet_count, ROUND(p.data_size / 1048576, 1) AS data_mb,
       ROUND(p.unfinished_data_size / 1048576, 1) AS unfinished_mb, p.estimated_finish_time
  FROM oceanbase.CDB_OB_MAJOR_COMPACTION c
  LEFT JOIN oceanbase.GV$OB_COMPACTION_PROGRESS p ON p.tenant_id = c.tenant_id AND p.type = 'MAJOR_MERGE' AND p.compaction_scn = c.frozen_scn
 WHERE c.tenant_id = 1002;
