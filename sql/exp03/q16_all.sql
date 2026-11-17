-- 第 3 章 · 查询 16-1 / 16-2：集合比较运算符 >= ALL —— 指导书 03 §2.3.6
-- 运行：bash scripts/run_sql.sh sql/exp03/q16_all.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ===================== 查询 16-1 =====================
-- 题意：2019 年出货量最高的供应商。"出货量" 取 SUM(l_quantity)（发出的件数）；"2019 年" 按发货日期
--       l_shipdate >= '2019-01-01' AND l_shipdate < '2020-01-01'（指导书 <= '2019-12-30' 漏了 12-31）
-- ① 主答案（预期 1 家，SUM = 3371）
SELECT l_suppkey, SUM(l_quantity) AS qty_2019
  FROM lineitem
 WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2020-01-01'
 GROUP BY l_suppkey
HAVING SUM(l_quantity) >= ALL (
        SELECT SUM(l_quantity) FROM lineitem
         WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2020-01-01'
         GROUP BY l_suppkey);

-- ② 参照：前 5 名（看是否并列）与供应商名称
SELECT l.l_suppkey, s.s_name, SUM(l.l_quantity) AS qty_2019
  FROM lineitem l JOIN supplier s ON l.l_suppkey = s.s_suppkey
 WHERE l.l_shipdate >= '2019-01-01' AND l.l_shipdate < '2020-01-01'
 GROUP BY l.l_suppkey, s.s_name ORDER BY qty_2019 DESC, l.l_suppkey LIMIT 5;

-- ③ 指导书日期写法 (<= '2019-12-30')：漏掉 12-31 当天的明细数，以及结果是否受影响
SELECT COUNT(*) AS lines_shipped_2019_12_31 FROM lineitem WHERE l_shipdate = '2019-12-31';
SELECT l_suppkey, SUM(l_quantity) AS qty_guide FROM lineitem
 WHERE l_shipdate >= '2019-01-01' AND l_shipdate <= '2019-12-30'
 GROUP BY l_suppkey
HAVING SUM(l_quantity) >= ALL (SELECT SUM(l_quantity) FROM lineitem
         WHERE l_shipdate >= '2019-01-01' AND l_shipdate <= '2019-12-30' GROUP BY l_suppkey);

-- ④ 执行计划
EXPLAIN
SELECT l_suppkey, SUM(l_quantity) AS qty_2019 FROM lineitem
 WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2020-01-01'
 GROUP BY l_suppkey
HAVING SUM(l_quantity) >= ALL (SELECT SUM(l_quantity) FROM lineitem
         WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2020-01-01' GROUP BY l_suppkey);

-- ===================== 查询 16-2 =====================
-- ⑤ 余额大于等于所有供应商的供应商：姓名、key、电话（应与查询 6 一致：892，9993.46）
SELECT s_name, s_suppkey, s_phone, s_acctbal FROM supplier
 WHERE s_acctbal >= ALL (SELECT s_acctbal FROM supplier);
-- ⑥ 与查询 6 的 MAX 写法做校验和对照
SELECT '>=all' AS w, COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_acctbal))) AS crc
  FROM supplier WHERE s_acctbal >= ALL (SELECT s_acctbal FROM supplier)
UNION ALL
SELECT 'q06_max', COUNT(*), SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_acctbal)))
  FROM supplier WHERE s_acctbal = (SELECT MAX(s_acctbal) FROM supplier);
EXPLAIN SELECT s_name, s_suppkey, s_phone FROM supplier WHERE s_acctbal >= ALL (SELECT s_acctbal FROM supplier);
