#!/usr/bin/env bash
# run.sh —— 运行第 5 章 JDBC 演示程序，输出同时写入 logs/exp05/run_<驱动>_<yyyymmdd_HHMMSS>.log
#
#   bash java/run.sh mysql                 # 主驱动 MySQL Connector/J 8.4.0（jdbc:mysql://）
#   bash java/run.sh oceanbase             # 对照驱动 OceanBase Connector/J 2.4.19（jdbc:oceanbase://）
#   bash java/run.sh mysql --keep          # 结束时保留 e05_ 表，供 obclient 复核（之后 bash scripts/clean_copies.sh）
#   bash java/run.sh mysql --steps=5.1,5.7 # 只跑指定步骤
#   EXP05_LOG_DIR=/tmp bash java/run.sh mysql --steps=5.4   # 日志写到别处（截图时用，不在仓库里留下新日志）
#
# 固定 JVM 参数：-Xmx256m（宿主空闲内存常只有 0.5～2 GB）；-Dfile.encoding / -Dstdout.encoding = UTF-8（避免中文乱码）。
# classpath 分隔符：Windows 版 java 用 ';'，整个 -cp 加引号。
set -euo pipefail

JAVA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB="$(cd "$JAVA_DIR/.." && pwd)"
cd "$JAVA_DIR"

MAIN="exp05.TpchJdbcDemo"

kind="${1:-}"
case "$kind" in
  mysql)     JAR="lib/mysql-connector-j-8.4.0.jar";  PREFIX="jdbc:mysql://" ;;
  oceanbase) JAR="lib/oceanbase-client-2.4.19.jar";  PREFIX="jdbc:oceanbase://" ;;
  *) echo "用法: bash java/run.sh <mysql|oceanbase> [--keep] [--steps=5.1,...]" >&2; exit 2 ;;
esac
shift
[[ -f "$JAR" ]] || { echo "缺少驱动 $JAR：先运行 bash java/fetch_driver.sh" >&2; exit 2; }
[[ -d out/main ]] || { echo "缺少 out/main：先运行 bash java/build.sh" >&2; exit 2; }

prop() { grep -E "^$1=" db.properties | head -1 | cut -d= -f2- | tr -d '\r'; }
URL="${PREFIX}$(prop host):$(prop port)/$(prop database)"
P="$(prop params)"; [[ -n "$P" ]] && URL="$URL?$P"

JVM_OPTS=(-Xmx256m -Dfile.encoding=UTF-8 -Dstdout.encoding=UTF-8 -Dstderr.encoding=UTF-8 -Dexp05.props=db.properties)
CP="out/main;${JAR}"
TS="$(date +%Y%m%d_%H%M%S)"
LOGDIR="${EXP05_LOG_DIR:-$LAB/logs/exp05}"
mkdir -p "$LOGDIR"
LOG="$LOGDIR/run_${kind}_${TS}.log"

{
  echo "-- run.sh | $(date '+%F %T %z') | driver=$kind ($JAR) | url=$URL | user=$(prop user) | password=****** | main=$MAIN | args=$*"
  echo "-- cmd: java ${JVM_OPTS[*]} -cp \"$CP\" $MAIN $kind $*"
  set +e
  java "${JVM_OPTS[@]}" -cp "$CP" "$MAIN" "$kind" "$@" 2>&1
  rc=$?
  set -e
  echo "-- end $(date '+%F %T %z') exit=$rc"
  exit $rc
} | tee "$LOG"
rc=${PIPESTATUS[0]}
echo "日志：$LOG"
exit "$rc"
