#!/usr/bin/env bash
# run_guide.sh —— 按指导书 05 §2.1.4 的步骤编译、运行其示例程序 OceanBase.java，实测示例中的问题。
#
#   bash java/guide/run_guide.sh        # 输出写 logs/exp05/guide_example.log
#
# G1 在源文件所在目录 javac，再 `java OceanBase`（指导书写法）       → 期望：找不到主类（类名应为 OceanBase.OceanBase）
# G2 回到包的上级目录 `java OceanBase.OceanBase`，仍用指导书的原值（root / 12345678 / 库 tpc）
# G3 用 -D 指向本实验环境（root@test、tpch_2024212936、表 e05_customer_t1）第 1 次运行
# G4 原样第 2 次运行（示例不幂等：CREATE TABLE 无 IF NOT EXISTS、表无主键）
# G5 obclient 侧看表结构与内容；G6 删除 e05_customer_t1
# 编译产物放 java/out/guide/（不入库）；只用 MySQL Connector/J 8.4.0（指导书同系列驱动）。
set -uo pipefail

GUIDE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JAVA_DIR="$(cd "$GUIDE_DIR/.." && pwd)"
LAB="$(cd "$JAVA_DIR/.." && pwd)"
# shellcheck source=../../scripts/_env.sh
source "$LAB/scripts/_env.sh"

JAR="$JAVA_DIR/lib/mysql-connector-j-8.4.0.jar"
[[ -f "$JAR" ]] || { echo "缺少 $JAR：先运行 bash java/fetch_driver.sh" >&2; exit 2; }
JAR_W="$(cygpath -w "$JAR")"
WORK="$JAVA_DIR/out/guide"
LOG="$LAB/logs/exp05/guide_example.log"
JVM=(-Xmx256m -Dfile.encoding=UTF-8 -Dstdout.encoding=UTF-8 -Dstderr.encoding=UTF-8)
OUR=(-Dob.url="jdbc:mysql://127.0.0.1:${OB_PORT}/${OB_DB}" -Dob.user="root@${OB_TENANT}" -Dob.password="$OB_TEST_PWD"
     -Dob.table=e05_customer_t1)
OUR_SHOWN="-Dob.url=jdbc:mysql://127.0.0.1:${OB_PORT}/${OB_DB} -Dob.user=root@${OB_TENANT} -Dob.password=****** -Dob.table=e05_customer_t1"

step() { printf '\n==== [%s] %s ====\n' "$1" "$2"; }
obt() { docker exec -i "$OB_CONTAINER" obclient -h127.0.0.1 -P"$OB_PORT" -u"root@${OB_TENANT}" -p"$OB_TEST_PWD" -D"$OB_DB" -t -e "$*"; }

rm -rf "$WORK"
mkdir -p "$WORK/OceanBase" "$(dirname "$LOG")"
cp "$GUIDE_DIR/OceanBase/OceanBase.java" "$WORK/OceanBase/"

{
  echo "-- run_guide.sh | $(date '+%F %T %z') | 驱动 $(basename "$JAR") | 工作目录 java/out/guide"

  step G1 "按指导书：源文件所在目录 javac，然后 java OceanBase"
  cd "$WORK/OceanBase"
  export CLASSPATH="$JAR_W;."
  echo "\$ cd java/out/guide/OceanBase"
  echo "\$ export CLASSPATH=\"<mysql-connector-j-8.4.0.jar>;.\"     # 指导书用 ':' 分隔（Linux），Windows 版 java 用 ';'"
  echo "\$ javac -encoding UTF-8 OceanBase.java"
  javac -encoding UTF-8 OceanBase.java; echo "javac exit=$?"
  echo "\$ ls"; ls
  echo "\$ java OceanBase"
  java "${JVM[@]}" OceanBase; echo "java exit=$?"

  step G2 "回到包的上级目录，用全限定类名运行（连接参数仍是指导书原值 root / 12345678 / 库 tpc）"
  cd "$WORK"
  echo "\$ cd java/out/guide && java OceanBase.OceanBase"
  java "${JVM[@]}" OceanBase.OceanBase; echo "java exit=$?"

  step G3 "指向本实验环境，第 1 次运行"
  echo "\$ obclient: DROP TABLE IF EXISTS e05_customer_t1   # 保证从空库开始"
  ob_q test "DROP TABLE IF EXISTS e05_customer_t1"; echo "exit=$?"
  echo "\$ java $OUR_SHOWN OceanBase.OceanBase"
  java "${JVM[@]}" "${OUR[@]}" OceanBase.OceanBase; echo "java exit=$?"

  step G4 "原样第 2 次运行（不幂等）"
  echo "\$ java $OUR_SHOWN OceanBase.OceanBase"
  java "${JVM[@]}" "${OUR[@]}" OceanBase.OceanBase; echo "java exit=$?"

  step G5 "obclient 侧查看表结构与内容"
  obt "SHOW CREATE TABLE e05_customer_t1\\G SELECT * FROM e05_customer_t1; SELECT COUNT(*) AS cnt, COUNT(DISTINCT c_customer_sk) AS distinct_sk FROM e05_customer_t1;"
  echo "exit=$?"

  step G6 "清理"
  obt "DROP TABLE IF EXISTS e05_customer_t1; SHOW TABLES LIKE 'e05%';"; echo "exit=$?"
  unset CLASSPATH
  echo
  echo "-- end $(date '+%F %T %z')"
} 2>&1 | tee "$LOG"
