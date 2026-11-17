#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 第 6 章 · T3 ① 系统级日志级别编排：记录日志目录大小 → sys 打开 sql.*:debug → test 跑标记查询
#   → sys 立即恢复 WDIAG 并确认 → 再记录日志目录大小。DEBUG 窗口只有几秒（看两个 run_sql 日志头尾时间）。
# 用法: bash sql/exp06/t3a_run.sh
# 中途被打断（Ctrl-C）时 trap 也会执行一次恢复。
# ---------------------------------------------------------------------------
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 2
restore() { bash scripts/run_sql.sh -t sys -o logs/exp06/t3a_syslog_restore_sys.trap.log sql/exp06/t3a_syslog_restore_sys.sql >/dev/null 2>&1; }
trap 'restore; exit 130' INT TERM

SNAP='cd /root/ob/log && date -u "+utc=%F %T.%N" && du -sb . && ls -1 observer.log* | wc -l && stat -c "%s %n" observer.log'
bash sql/exp06/sh_run.sh -n t3a_sys_level "before（打开 DEBUG 之前）" "$SNAP"
bash scripts/run_sql.sh -t sys sql/exp06/t3a_syslog_debug_on_sys.sql
bash scripts/run_sql.sh sql/exp06/t3a_sys_level_query.sql
bash scripts/run_sql.sh -t sys sql/exp06/t3a_syslog_restore_sys.sql
bash sql/exp06/sh_run.sh t3a_sys_level "after（恢复 WDIAG 之后）" "$SNAP"
