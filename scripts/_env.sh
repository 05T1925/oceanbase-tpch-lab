# shellcheck shell=bash
export MSYS_NO_PATHCONV=1
# ---------------------------------------------------------------------------
# 公共配置：被 scripts/ 下其他脚本 source，不单独执行。
# 改环境（容器名、密码、库名、镜像）只改这里，并同步 ENV.md。
# ---------------------------------------------------------------------------

LAB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# 容器与镜像（tag 4.2.1 实际为 OceanBase 4.2.1.7-107000162024060611；用 digest 钉死）
OB_CONTAINER="oblab"
OB_IMAGE="oceanbase/oceanbase-ce:4.2.1@sha256:c174318dd78f954e3b308494f9df464960ea26f1dae7b3696cb1ed9e782063ce"
OB_PORT=2881
OB_SOCK="/root/ob/run/sql.sock"   # 容器内本地 socket（指导书 sql.s-ock 为排版错字）

# 租户 / 用户 / 库（实验密码，仓库不推远端）
# root@sys 保持镜像默认空密码：镜像 4.2.1.7 设 OB_ROOT_PASSWORD 会在 bootstrap 后 obshell 1045 失败
# （见 logs/exp02/diag_boot1/SUMMARY.md），且手工改 sys 密码会让容器重启时 obd 连不上。
# 端口只绑 127.0.0.1，空密码 sys 不暴露到局域网。
OB_SYS_PWD=""
OB_TENANT="test"
OB_TEST_PWD="ObTest2936"          # root@test，镜像不支持用变量设置，ob_up.sh 首次启动后 ALTER USER
OB_DB="tpch_2024212936"

# pwd_arg <密码>：空密码时不输出任何参数（obclient 的裸 -p 会等待交互输入）
pwd_arg() { [ -n "$1" ] && printf -- '-p%s' "$1"; return 0; }

# TPC-H 原始数据（课程资料目录，只读）与容器内目录
TPCH_SRC="/c/Users/28641/Desktop/大三上/数据库系统原理/Experiment/课程实验说明及实验指导书/OceanBase-实验指导书/tpc-h数据"
TPCH_TRANSIT="/e/oblab/tpch"      # 中文路径 docker cp 失败时的 ASCII 中转目录（仅兜底）
TPCH_IN_CONTAINER="/root/tpch"

# 8 张金表：按外键依赖的"建立顺序"（父表在前）；删除时逆序
GOLD_TABLES=(region nation supplier part partsupp customer orders lineitem)

# 期望行数（与 docs/01 基线一致）
declare -A GOLD_ROWS=(
  [region]=5 [nation]=25 [supplier]=2000 [part]=40000
  [partsupp]=160000 [customer]=30000 [orders]=300000 [lineitem]=1199969
)

# ---------------------------------------------------------------------------
# ob_q <sys|test> <SQL...>
#   机器可读查询：无表头、Tab 分隔；默认连 tpch 库（sys 连 oceanbase 库）。
#   供脚本内部做判断用；需要留证的 SQL 一律走 run_sql.sh。
# ---------------------------------------------------------------------------
ob_q() {
  local tenant="$1"; shift
  local user pwd db
  if [ "$tenant" = "sys" ]; then
    user="root@sys"; pwd="$OB_SYS_PWD"; db="oceanbase"
  else
    user="root@${OB_TENANT}"; pwd="$OB_TEST_PWD"; db="${OB_Q_DB-$OB_DB}"   # OB_Q_DB="" 表示不指定库
  fi
  docker exec -i "$OB_CONTAINER" obclient -h127.0.0.1 -P"$OB_PORT" -u"$user" $(pwd_arg "$pwd") \
    ${db:+-D"$db"} -N -B -e "$*"
}

log_step() { printf '\n[%s] ==== %s ====\n' "$(date '+%F %T')" "$*"; }
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }
