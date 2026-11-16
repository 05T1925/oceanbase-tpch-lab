# 首次启动失败诊断（2026-11-17 00:27～00:28）

- 启动命令：`scripts/ob_up.sh` 初版（`-e MODE=mini -e OB_MEMORY_LIMIT=6G -e OB_DATAFILE_SIZE=10G -e OB_LOG_DISK_SIZE=6G -e OB_ROOT_PASSWORD=<sys密码>`），镜像 `oceanbase/oceanbase-ce:4.2.1@sha256:c174318d…`（OB 4.2.1.7-107000162024060611）
- 终端输出：`Initialize oceanbase-ce x` → `[ERROR] 127.0.0.1 obshell failed` → `[ERROR] Cluster init failed` → `deploy failed!`；容器 `Exited (1)`，`OOMKilled=false`，从 run 到退出 97 s。
- 时间线（`obd.log` 第 1049～1095 行）：
  1. 16:27:39 `alter system bootstrap …` 开始，16:28:40 返回（bootstrap **成功**）；
  2. 16:28:40.461 obd 执行 `alter user "root" IDENTIFIED BY <sys密码>`；
  3. 16:28:40.535 obd 以环境变量 `OB_ROOT_PASSWORD=<sys密码>` 启动 `obshell admin start`；
  4. 16:28:41.53 obshell 连接 observer：`Error 1045 (42000): Access denied for user 'root' (using password: YES)`（`log_obshell/obshell.log`），obshell 以 code 28 退出 → obd 判定 Cluster init failed。
- observer 自身：`observer.log`、`rootservice.log` 中 ERROR 级别行数 = **0**（原始大文件约 130 MB，已只保留结论不入库）；`observer.log.wf` 只有 1 条无害 WARN（devname 重写）。
- 结论：失败点在 obd→obshell 的密码初始化环节（改密后约 1 s 即用新密码登录被拒），与内存/磁盘无关。社区有同版本镜像 `obshell failed` 的报告（ask.oceanbase.com/t/topic/35615492）；另有帖子确认“手工改 sys root 密码后，容器重启时 obd 用旧密码连接报 1045，需 `obd cluster edit-config` 同步”（ask.oceanbase.com/t/topic/35610449）。
- 处理（用户授权）：删除本次新建的失败容器 `oblab` 与卷 `oblab_ob`、`oblab_obd`；改为 **不设 OB_ROOT_PASSWORD（sys 保持镜像默认空密码，保证重启时 obd 能连上）**、test 租户 root 在 boot 后用 `ALTER USER` 设密码、端口只绑 `127.0.0.1`。
