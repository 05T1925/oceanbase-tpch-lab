-- 第 4 章 · 收尾第 1 步：显式删除本章建立的全部触发器，并留证 SHOW TRIGGERS 为空（_通用约定 D5）
--   第 2 步 bash scripts/clean_copies.sh 删除 e04_ 副本；第 3 步 bash scripts/check_gold.sh（基线含"触发器 0"）
-- 运行：bash scripts/run_sql.sh sql/exp04/t9_cleanup_triggers.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

SELECT trigger_name, event_object_table, action_timing, event_manipulation
  FROM information_schema.TRIGGERS WHERE trigger_schema = DATABASE() ORDER BY trigger_name;

DROP TRIGGER IF EXISTS trg_e04_part_stage_ai;
DROP TRIGGER IF EXISTS trg_e04_part_audit_ai;
DROP TRIGGER IF EXISTS trg_e04_part_audit_au;
DROP TRIGGER IF EXISTS trg_e04_part_audit_ad;
DROP TRIGGER IF EXISTS trg_e04_lineitem_bi_dates;
DROP TRIGGER IF EXISTS trg_e04_lineitem_bu_dates;
DROP TRIGGER IF EXISTS trg_e04_orders_bi_balance;

SHOW TRIGGERS;
SELECT COUNT(*) AS triggers_left FROM information_schema.TRIGGERS WHERE trigger_schema = DATABASE();
SELECT table_name FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name LIKE 'e04%' ORDER BY table_name;
