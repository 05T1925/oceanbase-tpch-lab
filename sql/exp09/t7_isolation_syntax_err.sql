SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- ============================================================================
-- T7 隔离级别的设置 / 查看语法（指导书 08 §1.2.3）—— 单会话，run_sql.sh -f 运行
-- 只改本会话的变量，不改 GLOBAL（GLOBAL 的可改性见 logs/exp09/t7_global_isolation.md）。
-- 每次查看同时给出服务端为当前事务登记的级别（GV$OB_TRANSACTION_SCHEDULERS.isolation_level）。
-- ============================================================================
SELECT 'V0 默认' AS step, @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso, @@global.transaction_isolation AS glob_iso, @@tx_isolation AS tx_isolation_alias;
SHOW VARIABLES LIKE 'transaction_isolation';
SHOW VARIABLES LIKE 'tx_isolation';

-- ① 四种级别的 SET SESSION：RU 被映射为 RC，SERIALIZABLE 不被映射
SET SESSION TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SELECT 'V1 RU' AS step, @@transaction_isolation AS iso;
SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT 'V2 RC' AS step, @@transaction_isolation AS iso;
SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SELECT 'V3 RR' AS step, @@transaction_isolation AS iso;
SET SESSION TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SELECT 'V4 SER' AS step, @@transaction_isolation AS iso;
-- 关键对照：当前为 SERIALIZABLE 时再设 RU —— 若"映射为 RC"则应变为 READ-COMMITTED；若"拒绝"则保持 SERIALIZABLE
SET SESSION TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SELECT 'V4b 从 SER 设 RU' AS step, @@transaction_isolation AS iso;
-- 用变量赋值的写法设置 RU
SET SESSION transaction_isolation = 'READ-UNCOMMITTED';
SELECT 'V5 变量写法 RU' AS step, @@transaction_isolation AS iso;
-- 服务端登记：在 RU（已映射）下开一个事务，看 scheduler 视图
START TRANSACTION;
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
SELECT 'V6 RU 下的事务' AS step, isolation_level FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = CONNECTION_ID();
COMMIT;

-- ② 指导书 §1.2.3 方法(1)：START TRANSACTION ISOLATION LEVEL …（MySQL 没有这种写法）
START TRANSACTION ISOLATION LEVEL REPEATABLE READ;
ROLLBACK;
-- 指导书的拼写 READ COMMITED / READ UNCOMMITED（少一个 T）
SET TRANSACTION ISOLATION LEVEL READ COMMITED;
SET TRANSACTION ISOLATION LEVEL READ UNCOMMITED;

-- ③ 指导书 §1.2.1 列出的 START TRANSACTION READ ONLY：只读事务中写入
SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;
START TRANSACTION READ ONLY;
SELECT 'R1 只读事务中读' AS step, s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1;
ROLLBACK;
SELECT 'R2 只读事务回滚后' AS step, s_acctbal FROM e09_supplier WHERE s_suppkey = 1;

-- ④ "查看隔离级别"：事务内 SHOW VARIABLES 显示的是会话变量，SET TRANSACTION 设的"下一事务级别"看不出来
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
START TRANSACTION;
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
SHOW VARIABLES LIKE 'transaction_isolation';
SELECT 'S1 变量 vs 服务端登记' AS step, @@transaction_isolation AS var_iso, isolation_level AS server_iso FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = CONNECTION_ID();
COMMIT;
SELECT 'S2 结束后' AS step, @@transaction_isolation AS iso;
