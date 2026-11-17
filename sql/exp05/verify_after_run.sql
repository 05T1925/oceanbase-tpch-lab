SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 5 章 · obclient 侧复核 JDBC 程序留下的副本状态。
-- 前提：刚执行过 bash java/run.sh mysql --keep（e05_ 表保留）。复核完成后由下一次运行或 clean_copies.sh 删除副本。
-- 对照对象：该次运行日志 [5.3]～[5.8] 各节的回查结果与 SUMMARY 行。

-- [5.3] 副本最终行数与余额合计；JDBC 插入的中文行（字符数与字节数：utf8mb4 中一个汉字 3 字节）
SELECT COUNT(*) AS cnt, SUM(c_acctbal) AS sum_bal, SUM(c_custkey > 30000) AS new_rows FROM e05_customer;
SELECT c_custkey, c_name, c_acctbal, c_comment, CHAR_LENGTH(c_comment) AS chars, LENGTH(c_comment) AS bytes, HEX(SUBSTR(c_comment, 1, 3)) AS hex_first3
FROM e05_customer WHERE c_custkey > 30000;
SELECT constraint_name, constraint_type FROM information_schema.TABLE_CONSTRAINTS
WHERE table_schema = DATABASE() AND table_name = 'e05_customer' ORDER BY constraint_type;

-- [5.3] UPDATE ③ 的对照：同一条"值不变"的 UPDATE 在 obclient 中的回显（Rows matched 与 Changed）
UPDATE e05_customer SET c_mktsegment = c_mktsegment WHERE c_custkey BETWEEN 1 AND 10;

-- [5.4] 转账账户（2 = 621.65、3 = 6498.12、45 = 9983.38）；[5.6] 死锁两行；[5.8] 读-改-写两行（9 = 8294.07 丢失修改、8 = 6889.74）
SELECT e.c_custkey, g.c_acctbal AS gold, e.c_acctbal AS e05, e.c_acctbal - g.c_acctbal AS delta
FROM e05_customer e JOIN customer g ON g.c_custkey = e.c_custkey
WHERE e.c_custkey IN (2, 3, 45, 5, 6, 7, 8, 9) ORDER BY e.c_custkey;

-- [5.5] 批处理表：最后一次运行（④'）留下 1000 行
SELECT COUNT(*) AS cnt, MIN(id), MAX(id), SUM(amt) AS sum_amt FROM e05_batch;

-- [5.5] SQL 审计：本次运行各会话收到的 INSERT INTO e05_batch 语句（含预热）
-- 主会话（①②③ 每档预热 100 行 + 3 × 1000 行）应为 3 × 3100 = 9300 条、每条 1 行；rewrite 会话（④④' 每档预热 1 条 100 行 + 3 条各 1000 行）应为 8 条、共 6200 行
SELECT sid, COUNT(*) AS stmts, SUM(affected_rows) AS rows_affected, COUNT(DISTINCT tx_id) AS txs,
       MIN(LENGTH(query_sql)) AS min_len, MAX(LENGTH(query_sql)) AS max_len, ROUND(AVG(elapsed_time)) AS avg_us
FROM oceanbase.GV$OB_SQL_AUDIT
WHERE query_sql LIKE 'INSERT INTO e05_batch%' AND request_time > TIME_TO_USEC(NOW(6)) - 30 * 60 * 1000000
GROUP BY sid ORDER BY MIN(request_time);

-- [5.6] 外键小表
SELECT 'parent' AS t, COUNT(*) FROM e05_fk_parent UNION ALL SELECT 'child', COUNT(*) FROM e05_fk_child;

SHOW TABLES LIKE 'e05%';
