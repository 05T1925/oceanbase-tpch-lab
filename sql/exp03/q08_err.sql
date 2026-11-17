-- 第 3 章 · 查询 8（故意报错）：用原列名写 JOIN … USING —— 两表没有同名列，USING 无法使用
-- 运行：bash scripts/run_sql.sh -f sql/exp03/q08_err.sql（-f 下退出码恒 0，以日志 ERROR 行为准）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- 预期报错：USING 里的列必须在两侧表中都存在
SELECT COUNT(*) FROM lineitem JOIN orders USING (l_orderkey);
SELECT COUNT(*) FROM lineitem JOIN orders USING (o_orderkey);
