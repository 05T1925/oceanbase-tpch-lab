SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T3.3 / T3.4 · 索引管理中的报错与删除（run_sql.sh -f）。对象 e07_orders。
SET ob_query_timeout = 600000000;
SHOW INDEX FROM e07_orders;

-- ① 部分索引（指导书 §2.2 第 3 种"只包含满足条件表达式的元组"，PostgreSQL 语法）→ 预期 1064
CREATE INDEX idx_e07_open_price ON e07_orders (o_totalprice) WHERE o_orderstatus = 'O';
-- 替代：把过滤列放进多列索引的前导列（t3a 的 idx_e07_status_price 就是这样），或用函数索引把"非目标行"映射为 NULL
CREATE INDEX idx_e07_open_price ON e07_orders ((CASE WHEN o_orderstatus = 'O' THEN o_totalprice END));
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE (CASE WHEN o_orderstatus = 'O' THEN o_totalprice END) < 10000;
SELECT COUNT(*) AS n FROM e07_orders WHERE (CASE WHEN o_orderstatus = 'O' THEN o_totalprice END) < 10000;
DROP INDEX idx_e07_open_price ON e07_orders;

-- ② 指导书 §2.5.2 步骤 3 正文说"删除 orderscopy2_para_index 索引"，语句却删 orderscopy2_index_totalprice：按正文的索引名 → 预期 1091
ALTER TABLE e07_orders DROP INDEX orderscopy2_para_index;
-- 按语句（MySQL 的 ALTER TABLE … DROP INDEX 写法）→ 成功
ALTER TABLE e07_orders DROP INDEX idx_e07_totalprice;

-- ③ 指导书 §2.6.2 的 drop index x;（缺 ON 表名）→ 预期 1064；补上 ON → 成功
DROP INDEX idx_e07_status_price;
DROP INDEX idx_e07_status_price ON e07_orders;

-- ④ 删除不存在的索引 → 预期报错
DROP INDEX idx_e07_status_price ON e07_orders;

-- ⑤ 其余本章建的索引（唯一索引、函数索引）删除
DROP INDEX uk_e07_cust_date_clerk ON e07_orders;
DROP INDEX idx_e07_year_fn ON e07_orders;
SHOW INDEX FROM e07_orders;
SELECT table_name, index_name, column_name FROM information_schema.STATISTICS
 WHERE table_schema = DATABASE() AND table_name = 'e07_orders' ORDER BY index_name, seq_in_index;
