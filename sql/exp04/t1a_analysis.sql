-- 第 4 章 · T1-1 约束分析：SUPPLIER 每列的类型、可空性、现有约束，以及设计 CHECK / DEFAULT / 候选键所需的数据事实
--   只读金表 supplier / nation。表分配理由见 notes/exp04.md §3（指导书示例用 LINEITEM，本章用 SUPPLIER）
-- 运行：bash scripts/run_sql.sh sql/exp04/t1a_analysis.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 金表 supplier 的列定义（类型、可空、默认值）
SELECT ordinal_position AS pos, column_name, column_type, is_nullable, column_default
  FROM information_schema.COLUMNS
 WHERE table_schema = DATABASE() AND table_name = 'supplier' ORDER BY ordinal_position;

-- ② 金表 supplier 上已有的约束（P1 建的 1 个 PK + 1 个 FK）
SELECT constraint_name, constraint_type FROM information_schema.TABLE_CONSTRAINTS
 WHERE table_schema = DATABASE() AND table_name = 'supplier' ORDER BY constraint_type;

-- ③ 候选键候选：哪些列在数据上唯一（s_name / s_phone 应 2000/2000；s_address 也看一眼）
SELECT COUNT(*) AS suppliers, COUNT(DISTINCT s_suppkey) AS d_suppkey, COUNT(DISTINCT s_name) AS d_name,
       COUNT(DISTINCT s_phone) AS d_phone, COUNT(DISTINCT s_address) AS d_address, COUNT(DISTINCT s_acctbal) AS d_acctbal
  FROM supplier;

-- ④ CHECK 设计依据：余额的取值范围与负余额分布（最小 -990.13；< 0 共 198、< -900 共 21）
SELECT MIN(s_acctbal) AS min_bal, MAX(s_acctbal) AS max_bal, SUM(s_acctbal < 0) AS neg_rows,
       SUM(s_acctbal < -900) AS below_minus900, SUM(s_acctbal < -1000) AS below_minus1000
  FROM supplier;

-- ⑤ 第二个 CHECK 的依据：电话国家码 = s_nationkey + 10（TPC-H 规则，P1b 已验证 2000/2000 成立）
SELECT COUNT(*) AS suppliers, SUM(CAST(LEFT(s_phone, 2) AS UNSIGNED) = s_nationkey + 10) AS phone_cc_ok,
       SUM(s_phone LIKE '__-___-___-____') AS phone_format_ok
  FROM supplier;

-- ⑥ 外键依据：s_nationkey 都能在 nation 中找到；可空列现状（全部 NOT NULL，均无 NULL 值）
SELECT COUNT(*) AS orphan_nationkey FROM supplier s
 WHERE NOT EXISTS (SELECT 1 FROM nation n WHERE n.n_nationkey = s.s_nationkey + 0);
SELECT SUM(s_name IS NULL) AS null_name, SUM(s_address IS NULL) AS null_addr, SUM(s_phone IS NULL) AS null_phone,
       SUM(s_comment IS NULL) AS null_comment, SUM(s_comment = '') AS empty_comment, MAX(CHAR_LENGTH(s_comment)) AS max_comment_len
  FROM supplier;
