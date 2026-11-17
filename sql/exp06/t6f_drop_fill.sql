SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T6-⑥ 前置：删除 T6-⑤ 的填充副本 e06_fill（3 万行 × 2000 字符，任务已完成），减小全量合并的数据量。
--   e06_redo_test 保留到合并结束后再由 scripts/clean_copies.sh 清理。
-- ============================================================================
SELECT COUNT(*) AS fill_rows, SUM(LENGTH(v)) AS fill_bytes FROM e06_fill;
DROP TABLE e06_fill;
SELECT table_name FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name LIKE 'e06%';
