#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 幂等启动 OceanBase 容器 oblab：
#   - 容器不存在 -> docker run（MINI 模式，两个命名卷持久化）
#   - 已存在但停止 -> docker start
#   - 已在运行   -> 只做连通性检查
# 然后等待本次启动的 "boot success!"（默认最多 600 s），并确保 root@test 有密码。
# 只用 docker run/start，绝不 rm 任何容器或卷。
# 用法: bash scripts/ob_up.sh
# ---------------------------------------------------------------------------
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_env.sh
source "$SCRIPT_DIR/_env.sh"

BOOT_TIMEOUT="${OB_BOOT_TIMEOUT:-600}"
SINCE="$(date -u -d '-10 sec' +%Y-%m-%dT%H:%M:%SZ)"   # 只看本次启动之后的日志
NEED_WAIT=1

if docker container inspect "$OB_CONTAINER" >/dev/null 2>&1; then
  if [ "$(docker inspect -f '{{.State.Running}}' "$OB_CONTAINER")" = "true" ]; then
    echo "容器 $OB_CONTAINER 已在运行"; NEED_WAIT=0
  else
    log_step "docker start $OB_CONTAINER"
    docker start "$OB_CONTAINER"
  fi
else
  log_step "docker run $OB_CONTAINER ($OB_IMAGE)"
  # 镜像 4.2.1.7 的变量（见容器内 /root/boot/_env）：MODE / OB_MEMORY_LIMIT / OB_DATAFILE_SIZE /
  # OB_LOG_DISK_SIZE / OB_ROOT_PASSWORD(=sys 密码)；不存在 OB_SYS_PASSWORD / OB_TENANT_PASSWORD。
  # 故意不设 OB_ROOT_PASSWORD：设了会在 bootstrap 后 obshell 1045 失败（logs/exp02/diag_boot1/SUMMARY.md）。
  # 端口只绑 127.0.0.1（sys 为空密码，不暴露到局域网）；租户密码在下面用 ALTER USER 设置。
  docker run -d --name "$OB_CONTAINER" -p "127.0.0.1:$OB_PORT:2881" \
    -e MODE=mini \
    -e OB_MEMORY_LIMIT=6G -e OB_DATAFILE_SIZE=10G -e OB_LOG_DISK_SIZE=6G \
    -v oblab_ob:/root/ob -v oblab_obd:/root/.obd/cluster \
    "$OB_IMAGE"
fi

if [ "$NEED_WAIT" -eq 1 ]; then
  log_step "等待 boot success!（上限 ${BOOT_TIMEOUT}s）"
  T0=$(date +%s)
  while :; do
    LOGS="$(docker logs --since "$SINCE" "$OB_CONTAINER" 2>&1 || true)"
    if grep -q 'boot success!' <<<"$LOGS"; then
      echo "boot success!（用时 $(( $(date +%s) - T0 ))s）"; break
    fi
    if grep -qE 'boot failed!|deploy failed!' <<<"$LOGS" || \
       [ "$(docker inspect -f '{{.State.Running}}' "$OB_CONTAINER")" != "true" ]; then
      echo "$LOGS" | tail -100; die "启动失败，见上方 docker logs 尾部"
    fi
    if [ $(( $(date +%s) - T0 )) -ge "$BOOT_TIMEOUT" ]; then
      echo "$LOGS" | tail -100; die "超过 ${BOOT_TIMEOUT}s 未出现 boot success!"
    fi
    sleep 10
  done
fi

log_step "连通性检查"
ob_q sys "SELECT 'sys ok', VERSION()" || die "root@sys 无法登录"

# root@test：先用约定密码试；失败再试空密码（镜像首次启动时为空），成功则设为约定密码
if OB_Q_DB="" ob_q test "SELECT 'test ok', VERSION()" 2>/dev/null; then
  :
elif docker exec -i "$OB_CONTAINER" obclient -h127.0.0.1 -P"$OB_PORT" -uroot@"$OB_TENANT" -N -B \
       -e "ALTER USER root IDENTIFIED BY '$OB_TEST_PWD'" ; then
  echo "已为 root@${OB_TENANT} 设置实验密码（见 ENV.md）"
  OB_Q_DB="" ob_q test "SELECT 'test ok', VERSION()"
else
  die "root@${OB_TENANT} 既不能用约定密码也不能用空密码登录"
fi
