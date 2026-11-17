-- 第 3 章 · 查询 24：向订单表插入一条订单（在副本 e03_orders 上执行；DML 顺序第 1 步）—— 指导书 03 §2.3.9
--   数据沿用指导书示例：orderkey 1200001（订单号最大值为 1200000，不冲突）、custkey 20045
--   指导书把整数写成字符串字面量 '1200001'（靠隐式转换）；这里写成数值字面量，并给出列清单
-- 运行：bash scripts/run_sql.sh sql/exp03/q24_insert.sql（前置：dml_00_copies.sql）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- 执行前：主键不冲突、客户存在（副本没有外键，引用完整性要自己检查）、副本行数
SELECT (SELECT MAX(o_orderkey) FROM e03_orders) AS max_orderkey,
       (SELECT COUNT(*) FROM e03_orders WHERE o_orderkey = 1200001) AS pk_exists,
       (SELECT COUNT(*) FROM customer WHERE c_custkey = 20045) AS customer_exists,
       (SELECT COUNT(*) FROM e03_orders) AS rows_before;

INSERT INTO e03_orders (o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate, o_orderpriority, o_clerk, o_shippriority, o_comment)
VALUES (1200001, 20045, 'F', 61365.24, '2017-03-19', '2-HIGH', 'Clerk#000000098', 0, 'furiously special f');

-- 执行后：行数 +1；按主键查回
SELECT COUNT(*) AS rows_after FROM e03_orders;
SELECT * FROM e03_orders WHERE o_orderkey = 1200001;

-- 与金表按主键连接核对：副本比金表多且只多这一行；金表中的 300000 行在副本中全部存在且整行相同
SELECT (SELECT COUNT(*) FROM e03_orders e LEFT JOIN orders g ON e.o_orderkey = g.o_orderkey WHERE g.o_orderkey IS NULL) AS rows_only_in_copy,
       (SELECT GROUP_CONCAT(e.o_orderkey) FROM e03_orders e LEFT JOIN orders g ON e.o_orderkey = g.o_orderkey WHERE g.o_orderkey IS NULL) AS keys_only_in_copy,
       (SELECT COUNT(*) FROM orders g LEFT JOIN e03_orders e ON e.o_orderkey = g.o_orderkey WHERE e.o_orderkey IS NULL) AS rows_only_in_gold,
       (SELECT COUNT(*) FROM orders g JOIN e03_orders e ON e.o_orderkey = g.o_orderkey
         WHERE CONCAT_WS('|', e.o_custkey, e.o_orderstatus, e.o_totalprice, e.o_orderdate, e.o_orderpriority, e.o_clerk, e.o_shippriority, e.o_comment)
            <> CONCAT_WS('|', g.o_custkey, g.o_orderstatus, g.o_totalprice, g.o_orderdate, g.o_orderpriority, g.o_clerk, g.o_shippriority, g.o_comment)) AS common_rows_changed;

-- 金表未被触碰
SELECT COUNT(*) AS gold_orders_rows, SUM(o_orderkey = 1200001) AS gold_has_1200001 FROM orders;
