-- 第 4 章 · T4（故意报错）：指导书 §2.4.1.1 E.g. 原句——SELECT 列表中的 P_BRAND 没有指明来自 T1 还是 T2
-- 运行：bash scripts/run_sql.sh -f sql/exp04/t4_err.sql（-f 下退出码恒 0，以日志 ERROR 行为准）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

select P_BRAND, T1. P_MFGR, T2. P_MFGR
from part as T1, part as T2 where T1. P_BRAND = T2. P_BRAND and T1. P_MFGR <> T2. P_MFGR;
