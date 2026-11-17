SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T2.3 · 能成功的分区管理操作（每步前后计数）。对象：e07_orders_y（按年，无 MAXVALUE）、e07_orders_p0（指导书示例）。
-- 结束时 e07_orders_y 恢复为 7 个分区、300000 行（后续 T2.4、T4 还要用）；e07_orders_p0 用完即删。
SET ob_query_timeout = 600000000;

-- ① 单表分区数上限（D9：默认 8192，租户级参数）
SHOW PARAMETERS LIKE 'max_partition_num';

-- ② 按年表追加 2022 年分区（无 MAXVALUE 时可以 ADD；D10 说是在线 DDL、只改元数据——看耗时）
ALTER TABLE e07_orders_y ADD PARTITION (PARTITION p2022 VALUES LESS THAN (2023));
SELECT partition_name, partition_ordinal_position AS pos, partition_description FROM information_schema.PARTITIONS
 WHERE table_schema = DATABASE() AND table_name = 'e07_orders_y' ORDER BY pos;
-- 追加后 2022 年的订单可以插入（t2e ⑥ 在追加前报 1526），并落在 p2022
INSERT INTO e07_orders_y VALUES (1200001, 10, 'O', 100.00, '2022-01-05', '5-LOW', 'Clerk#000000001', 0, 'p6 new year');
SELECT 'p2022' AS part, COUNT(*) AS n, MIN(o_orderkey) AS k FROM e07_orders_y PARTITION (p2022);
-- 滚动窗口的另一端：DROP PARTITION 删掉整个分区连同其中的数据（这里删的是刚加的 p2022，表恢复原状）
SELECT COUNT(*) AS before_drop FROM e07_orders_y;
ALTER TABLE e07_orders_y DROP PARTITION p2022;
SELECT COUNT(*) AS after_drop, (SELECT COUNT(*) FROM e07_orders_y WHERE o_orderkey = 1200001) AS row_1200001 FROM e07_orders_y;

-- ③ 按分区查询（指导书 §1.7.2 语法）：只读 p2019；与 WHERE 条件写法结果相同
SELECT COUNT(*) AS n, SUM(o_totalprice) AS total FROM e07_orders_y PARTITION (p2019);
SELECT COUNT(*) AS n, SUM(o_totalprice) AS total FROM e07_orders_y WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01';
-- 一次列多个分区
SELECT COUNT(*) AS n_2019_2020 FROM e07_orders_y PARTITION (p2019, p2020);

-- ④ TRUNCATE PARTITION：清空 p2 的 28 行，分区保留
SELECT 'before' AS t, (SELECT COUNT(*) FROM e07_orders_p0 PARTITION (p2)) AS p2_rows, (SELECT COUNT(*) FROM e07_orders_p0) AS total;
ALTER TABLE e07_orders_p0 TRUNCATE PARTITION p2;
SELECT 'after' AS t, (SELECT COUNT(*) FROM e07_orders_p0 PARTITION (p2)) AS p2_rows, (SELECT COUNT(*) FROM e07_orders_p0) AS total;

-- ⑤ DROP PARTITION：删除 p3（24 行）——分区与其中的数据一起消失；原 [200, 300) 区间并入下一个分区 p_4
SELECT 'before' AS t, (SELECT COUNT(*) FROM e07_orders_p0 PARTITION (p3)) AS p3_rows, (SELECT COUNT(*) FROM e07_orders_p0) AS total;
ALTER TABLE e07_orders_p0 DROP PARTITION p3;
SELECT 'after' AS t, (SELECT COUNT(*) FROM e07_orders_p0) AS total,
       (SELECT COUNT(*) FROM e07_orders_p0 WHERE o_orderkey BETWEEN 200 AND 299) AS rows_200_299;
SELECT partition_name, partition_description FROM information_schema.PARTITIONS
 WHERE table_schema = DATABASE() AND table_name = 'e07_orders_p0' ORDER BY partition_ordinal_position;
-- 订单号 250（原属 p3 的区间，原始数据中不存在）现在插入会落在 p_4
INSERT INTO e07_orders_p0 VALUES (250, 10, 'O', 100.00, '2021-01-05', '5-LOW', 'Clerk#000000001', 0, 'p6 after drop p3');
SELECT 'p_4' AS part, o_orderkey, o_comment FROM e07_orders_p0 PARTITION (p_4) WHERE o_orderkey < 320;

-- ⑥ 指导书示例表用完即删（控制同时存在的 e07_ 大副本数）
DROP TABLE e07_orders_p0;
SELECT table_name FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name LIKE 'e07%' ORDER BY table_name;
