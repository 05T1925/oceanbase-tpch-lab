#!/usr/bin/env bash
# build.sh —— 编译第 5 章 JDBC 工程：java/src/**/*.java → java/out/main/
#
#   bash java/build.sh
#
# 只依赖 JDK 自带的 java.sql 接口，编译时不需要任何驱动 jar（驱动只在运行时由 run.sh 放进 classpath）。
# 同时把工具链版本写入 logs/exp05/t1_env.log，编译输出写入 logs/exp05/build.log（设 EXP05_LOG_DIR 时写到该目录）。
set -euo pipefail

JAVA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB="$(cd "$JAVA_DIR/.." && pwd)"
LOGDIR="${EXP05_LOG_DIR:-$LAB/logs/exp05}"   # EXP05_LOG_DIR=/tmp 可把日志写到仓库外（截图时用）
mkdir -p "$LOGDIR"
cd "$JAVA_DIR"

{
  echo "-- t1_env | $(date '+%F %T %z')"
  echo '$ java -version'
  java -version 2>&1
  echo '$ javac -version'
  javac -version 2>&1
  echo "JAVA_HOME=${JAVA_HOME:-（未设置）}"
  echo "java  → $(command -v java)"
  echo "javac → $(command -v javac)"
  echo '$ mvn -v（未使用，仅记录）'
  (mvn -v 2>&1 | head -3) || echo "mvn 不可用"
  echo '$ uname -a'
  uname -a
  echo '$ grep -E "MemTotal|MemFree" /proc/meminfo（宿主内存，Git Bash 的 /proc 映射）'
  grep -E "MemTotal|MemFree" /proc/meminfo
  echo '$ sha1sum lib/*.jar（由 fetch_driver.sh 下载并校验）'
  sha1sum lib/*.jar 2>/dev/null || echo "（java/lib 下没有 jar，先运行 bash java/fetch_driver.sh）"
  echo '$ unzip -l <jar>：本地库（.dll/.so/.dylib/.jnilib）与 class 文件个数（判断是否纯 Java 的 Type 4 驱动）'
  for j in lib/*.jar; do
    [[ -f "$j" ]] || continue
    printf '%s  native_libs=%s  classes=%s  services=%s\n' "$j" "$(unzip -l "$j" | grep -ciE '\.(dll|so|dylib|jnilib)$')" \
      "$(unzip -l "$j" | grep -c '\.class$')" "$(unzip -p "$j" META-INF/services/java.sql.Driver 2>/dev/null | tr -d '\r' | head -1)"
  done
} | tee "$LOGDIR/t1_env.log"

{
  echo
  echo "-- build | $(date '+%F %T %z')"
  rm -rf out/main
  mkdir -p out/main
  mapfile -t SRC < <(find src -name '*.java' | sort)
  echo "\$ javac -encoding UTF-8 --release 21 -Xlint:all -d out/main ${SRC[*]}"
  set +e
  javac -encoding UTF-8 --release 21 -Xlint:all -d out/main "${SRC[@]}" 2>&1
  rc=$?
  set -e
  echo "javac exit=$rc"
  if [[ $rc -eq 0 ]]; then
    echo "生成的 class："
    find out/main -name '*.class' | sort
  fi
  echo "-- end $(date '+%F %T %z') rc=$rc"
  exit $rc
} 2>&1 | tee "$LOGDIR/build.log"
exit "${PIPESTATUS[0]}"
