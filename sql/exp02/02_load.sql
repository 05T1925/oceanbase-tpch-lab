-- 第 2 章 · 导入 8 张表（指导书 02 v1.4 §2.3.4）
-- 与指导书的差异：
--   ① 指导书 LINES TERMINATED BY '\n'，但数据文件是 CRLF → 必须 '\r\n'，否则每行末列多一个 \r 且【不会报错】
--      （各表末列实际最大长度恰好比定义上限少 1，\r 塞得下；严格模式也拦不住，只能靠 verify_tpch.sql 的 \r 计数发现）
--   ② 数据路径为容器内 /root/tpch（secure_file_priv 已由 02b 在 test 租户设为此目录）
--   ③ 加 /*+ PARALLEL(4) */ 并行导入（需 obclient -c 才不会被当注释剥掉）
--   ④ 会话级调大超时：默认 ob_query_timeout=10s，lineitem 120 万行不够
-- 每条 LOAD DATA 的耗时见 obclient -vvv 回显的 "(x sec)"
-- 运行：bash scripts/run_sql.sh sql/exp02/02_load.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

SET ob_query_timeout = 3600000000;
SET ob_trx_timeout   = 3600000000;
SHOW VARIABLES LIKE 'secure_file_priv';

LOAD DATA /*+ PARALLEL(4) */ INFILE '/root/tpch/region.txt'   INTO TABLE region   FIELDS TERMINATED BY '|' LINES TERMINATED BY '\r\n';
LOAD DATA /*+ PARALLEL(4) */ INFILE '/root/tpch/nation.txt'   INTO TABLE nation   FIELDS TERMINATED BY '|' LINES TERMINATED BY '\r\n';
LOAD DATA /*+ PARALLEL(4) */ INFILE '/root/tpch/supplier.txt' INTO TABLE supplier FIELDS TERMINATED BY '|' LINES TERMINATED BY '\r\n';
LOAD DATA /*+ PARALLEL(4) */ INFILE '/root/tpch/part.txt'     INTO TABLE part     FIELDS TERMINATED BY '|' LINES TERMINATED BY '\r\n';
LOAD DATA /*+ PARALLEL(4) */ INFILE '/root/tpch/partsupp.txt' INTO TABLE partsupp FIELDS TERMINATED BY '|' LINES TERMINATED BY '\r\n';
LOAD DATA /*+ PARALLEL(4) */ INFILE '/root/tpch/customer.txt' INTO TABLE customer FIELDS TERMINATED BY '|' LINES TERMINATED BY '\r\n';
LOAD DATA /*+ PARALLEL(4) */ INFILE '/root/tpch/orders.txt'   INTO TABLE orders   FIELDS TERMINATED BY '|' LINES TERMINATED BY '\r\n';

-- [U14] lineitem 导入前后的 memstore（是否触发 -4030 见下方 LOAD DATA 的返回）
SELECT tenant_id, active_span, freeze_trigger, freeze_cnt, memstore_used, memstore_limit FROM oceanbase.GV$OB_MEMSTORE;
LOAD DATA /*+ PARALLEL(4) */ INFILE '/root/tpch/lineitem.txt' INTO TABLE lineitem FIELDS TERMINATED BY '|' LINES TERMINATED BY '\r\n';
SELECT tenant_id, active_span, freeze_trigger, freeze_cnt, memstore_used, memstore_limit FROM oceanbase.GV$OB_MEMSTORE;

-- 导入后行数
SELECT 'region' AS t, COUNT(*) AS n FROM region
UNION ALL SELECT 'nation',   COUNT(*) FROM nation
UNION ALL SELECT 'supplier', COUNT(*) FROM supplier
UNION ALL SELECT 'part',     COUNT(*) FROM part
UNION ALL SELECT 'partsupp', COUNT(*) FROM partsupp
UNION ALL SELECT 'customer', COUNT(*) FROM customer
UNION ALL SELECT 'orders',   COUNT(*) FROM orders
UNION ALL SELECT 'lineitem', COUNT(*) FROM lineitem;
