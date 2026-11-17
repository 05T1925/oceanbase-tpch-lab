SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T3 ① 立即恢复系统级日志级别为原值 WDIAG（sys 租户），并查询确认。
-- ============================================================================
ALTER SYSTEM SET syslog_level = 'WDIAG';
SHOW PARAMETERS LIKE 'syslog_level';
SELECT name, value FROM oceanbase.GV$OB_PARAMETERS WHERE name = 'syslog_level';
