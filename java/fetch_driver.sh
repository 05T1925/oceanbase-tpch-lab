#!/usr/bin/env bash
# fetch_driver.sh —— 从 Maven Central 下载第 5 章用到的两个 JDBC 驱动到 java/lib/，并校验 SHA-1。
#
#   bash java/fetch_driver.sh            # 已存在且校验通过的 jar 跳过下载
#   bash java/fetch_driver.sh --force    # 强制重新下载
#
# 校验分三处：①脚本里钉死的 SHA-1（审查窗口预探时记录，见基线 E20）；②Maven Central 上的 .sha1 文件；
# ③本地 sha1sum 计算值。三者必须完全一致，否则删除下载的文件并以退出码 1 结束。
# jar 不入库（.gitignore 已忽略 java/lib/ 与 *.jar）。输出同时写 logs/exp05/fetch_driver.log。
set -euo pipefail

JAVA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB="$(cd "$JAVA_DIR/.." && pwd)"
LIB="$JAVA_DIR/lib"
LOG="${EXP05_LOG_DIR:-$LAB/logs/exp05}/fetch_driver.log"   # EXP05_LOG_DIR=/tmp 可把日志写到仓库外（截图时用）
REPO="https://repo1.maven.org/maven2"
FORCE=0
[[ "${1:-}" == "--force" ]] && FORCE=1

# 名称 | Maven 路径（groupId 转目录/artifactId/version） | 文件名 | 钉死的 SHA-1
DRIVERS=(
  "mysql|com/mysql/mysql-connector-j/8.4.0|mysql-connector-j-8.4.0.jar|b1bc0f47bcad26ad5f9bceefb63fcb920d868fca"
  "oceanbase|com/oceanbase/oceanbase-client/2.4.19|oceanbase-client-2.4.19.jar|ff471325103e1413c4296f46ce6da9973d15fe68"
)

mkdir -p "$LIB" "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1

echo "-- fetch_driver.sh | $(date '+%F %T %z') | repo=$REPO | force=$FORCE"
rc=0
for d in "${DRIVERS[@]}"; do
  IFS='|' read -r name path file pinned <<<"$d"
  jar="$LIB/$file"
  url="$REPO/$path/$file"
  echo
  echo "== [$name] $file"
  echo "   url    : $url"
  echo "   pinned : $pinned"
  if [[ -f "$jar" && $FORCE -eq 0 ]]; then
    have="$(sha1sum "$jar" | awk '{print $1}')"
    if [[ "$have" == "$pinned" ]]; then
      echo "   本地已存在且 SHA-1 一致，跳过下载（--force 可重下）"
      echo "   size   : $(stat -c %s "$jar") bytes"
      echo "   sha1   : $have  OK"
      continue
    fi
    echo "   本地文件 SHA-1 不一致（$have），重新下载"
  fi
  tmp="$jar.part"
  rm -f "$tmp"
  curl -fsSL --retry 2 --connect-timeout 20 -o "$tmp" "$url"
  remote="$(curl -fsSL --retry 2 --connect-timeout 20 "$url.sha1" | tr -d ' \r\n' | cut -c1-40)"
  local_sum="$(sha1sum "$tmp" | awk '{print $1}')"
  echo "   remote : $remote   ($url.sha1)"
  echo "   local  : $local_sum"
  echo "   size   : $(stat -c %s "$tmp") bytes"
  if [[ "$remote" == "$pinned" && "$local_sum" == "$pinned" ]]; then
    mv -f "$tmp" "$jar"
    echo "   结果   : OK（钉死值 = 远端 .sha1 = 本地计算值）→ $jar"
  else
    rm -f "$tmp"
    echo "   结果   : FAIL（三处 SHA-1 不一致，已删除下载文件）"
    rc=1
  fi
done
echo
echo "-- java/lib 内容："
ls -l "$LIB"
echo "-- end $(date '+%F %T %z') rc=$rc"
exit $rc
