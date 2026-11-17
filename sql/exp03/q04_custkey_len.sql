-- 第 3 章 · 查询 4：客户 key 由 2 个字符组成、地址长度不小于 18 —— 指导书 03 §2.3.2
-- 运行：bash scripts/run_sql.sh sql/exp03/q04_custkey_len.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 主答案（推荐写法：数值区间，可用主键范围扫描）。预期 63 行（基线 §3 03-Q4）
SELECT c_custkey, c_name, c_address, CHAR_LENGTH(c_address) AS addr_chars
  FROM customer
 WHERE c_custkey BETWEEN 10 AND 99
   AND CHAR_LENGTH(c_address) >= 18
 ORDER BY c_custkey;

-- ② 三种"2 个字符"写法的结果比较（行数 + 校验和必须一致）
--    w1 数值区间；w2 显式转成字符串再数字符；w3 指导书 LIKE '__'（整数列与字符串模式匹配，依赖隐式转换）
SELECT 'w1_between' AS w, COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', c_custkey, c_name))) AS crc
  FROM customer WHERE c_custkey BETWEEN 10 AND 99 AND CHAR_LENGTH(c_address) >= 18
UNION ALL
SELECT 'w2_char_length', COUNT(*), SUM(CRC32(CONCAT_WS('|', c_custkey, c_name)))
  FROM customer WHERE CHAR_LENGTH(CAST(c_custkey AS CHAR)) = 2 AND CHAR_LENGTH(c_address) >= 18
UNION ALL
SELECT 'w3_guide_like', COUNT(*), SUM(CRC32(CONCAT_WS('|', c_custkey, c_name)))
  FROM customer WHERE c_custkey LIKE '__' AND LENGTH(c_address) >= 18;

-- ③ 计划对比：数值区间能走主键范围（range），LIKE '__' 只能全表扫描后逐行转换比较
EXPLAIN SELECT c_name FROM customer WHERE c_custkey BETWEEN 10 AND 99 AND CHAR_LENGTH(c_address) >= 18;
EXPLAIN SELECT c_name FROM customer WHERE c_custkey LIKE '__' AND LENGTH(c_address) >= 18;

-- ④ LENGTH 是字节数、CHAR_LENGTH 是字符数：本数据地址全是 ASCII，两者相同；中文字符串上两者不同
SELECT SUM(LENGTH(c_address) <> CHAR_LENGTH(c_address)) AS addr_rows_len_differs,
       LENGTH('数据库') AS len_bytes_utf8, CHAR_LENGTH('数据库') AS char_len
  FROM customer;

-- ⑤ 与基线（63 行）差 1 行的排查：custkey=45 的地址末尾有一个空格（原始 txt 中就有，HEX 20）。
--    VARCHAR 保留尾随空格，按原值算 18 个字符（满足 >=18）；若先 TRIM 则只有 17 个、结果变 63。
SELECT c_custkey, CONCAT('[', c_address, ']') AS addr_bracketed, CHAR_LENGTH(c_address) AS chars,
       CHAR_LENGTH(TRIM(c_address)) AS chars_trimmed, HEX(RIGHT(c_address, 1)) AS last_char_hex
  FROM customer
 WHERE c_custkey BETWEEN 10 AND 99 AND CHAR_LENGTH(c_address) >= 18 AND CHAR_LENGTH(TRIM(c_address)) < 18;
SELECT COUNT(*) AS rows_raw_len_ge_18,
       SUM(CHAR_LENGTH(TRIM(c_address)) >= 18) AS rows_trimmed_len_ge_18
  FROM customer WHERE c_custkey BETWEEN 10 AND 99 AND CHAR_LENGTH(c_address) >= 18;
SELECT COUNT(*) AS customers_addr_trailing_space FROM customer WHERE c_address LIKE '% ';
