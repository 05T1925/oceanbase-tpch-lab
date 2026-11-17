-- 第 3 章 · 查询 22（故意报错）：SQL 标准的 UNIQUE 谓词（指导书 03 §2.2 实验内容 4 提到"unique 的嵌套查询"）
--   教材写法：WHERE UNIQUE (SELECT …)；MySQL 不支持该谓词，探针看 OB 4.2.1 的反应
-- 运行：bash scripts/run_sql.sh -f sql/exp03/q22_err.sql（-f 下退出码恒 0，以日志 ERROR 行为准）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- 教材式：每个订单中零件都不重复的订单数（只看小范围订单）
SELECT COUNT(*) FROM orders o
 WHERE o.o_orderkey <= 100
   AND UNIQUE (SELECT l.l_partkey FROM lineitem l WHERE l.l_orderkey = o.o_orderkey);

-- 等价改写（可执行）：NOT EXISTS + GROUP BY … HAVING COUNT(*) > 1
SELECT COUNT(*) AS orders_with_unique_parts FROM orders o
 WHERE o.o_orderkey <= 100
   AND NOT EXISTS (SELECT l.l_partkey FROM lineitem l WHERE l.l_orderkey = o.o_orderkey
                    GROUP BY l.l_partkey HAVING COUNT(*) > 1);
