-- 第 3 章 · 查询 29（故意报错）：别名 ‘Rank’ 含弯引号后，用普通名字 Rank 去引用它会找不到列
-- 运行：bash scripts/run_sql.sh -f sql/exp03/q29_err.sql（-f 下退出码恒 0，以日志 ERROR 行为准）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- 预期报错：Unknown column（真实列名是 ‘Rank’，带两个弯引号）
SELECT Rank FROM (select O_ORDERKEY ,O_TOTALPRICE,rank() over(order by O_TOTALPRICE desc) as ‘Rank’ from ORDERS) t LIMIT 3;
