# 数据库系统原理课程实验（OceanBase CE 4.2.1 + TPC-H SF=0.2）

个人作业仓库：2024212936 刘文涛。只管文本产物（SQL、脚本、日志、笔记、报告），本地仓库 + GitHub 私有远端（审查通过后由本人推送）。

## 目录

| 路径 | 内容 |
|---|---|
| `docs/` | 总体规划、事实基线、各阶段任务卡、审查记录、证据矩阵 |
| `ENV.md` | 环境事实（版本、容器、连接方式、金表基线、已知问题） |
| `scripts/` | 部署 / 导入 / 重置 / 运行 SQL 的脚本 |
| `sql/expNN/` | 每章 SQL（exp01=指导书01 … exp06=06-1，exp07=06-2，exp08=07，exp09=08） |
| `logs/expNN/` | 与 sql 同名的 .log 原始输出（禁止手改） |
| `java/` | 第 5 章 JDBC 工程 |
| `notes/expNN.md` | 每章报告素材 |
| `evidence/` | 截图与截图清单 |
| `report/` | 最终报告 |

## 从零复现（P1：环境 + 数据）

前提：Windows + Docker Desktop（WSL2，`.wslconfig` 给到 `memory=10GB`）+ Git Bash；Docker 能拉 Docker Hub（本机走 Clash 代理 `127.0.0.1:7897`）；宿主空闲内存尽量 ≥4 GB。环境事实见 `ENV.md`。

```bash
cd "/c/Users/28641/Desktop/大三上/数据库系统原理/Experiment/lab"
export MSYS_NO_PATHCONV=1                       # Git Bash 必须：防止 /root/... 被改写成 Windows 路径

# 1) 拉镜像（tag 4.2.1 = OB 4.2.1.7；脚本里用 digest 钉死）
docker pull oceanbase/oceanbase-ce:4.2.1

# 2) 启动容器 oblab（幂等；首次约 2.5 分钟到 boot success!，并给 root@test 设密码）
bash scripts/ob_up.sh

# 3) 一键：建库 → 建表 → 拷数据 → secure_file_priv → 导入 → verify → 加 8PK+8FK → verify → 比对基线（约 2.5 分钟）
bash scripts/load_tpch.sh                       # 日志在 logs/exp02/load_<时间戳>/

# 4) 以后每个阶段结束：金表与基线比对（47 项）
bash scripts/check_gold.sh
```

P1 首次是逐步手工执行的，留证日志都在 `logs/exp02/`（`00_create_database` → `01_create_tables` → `copy_data` → `02a/02b/02c` secure_file_priv → `02_load` → `verify_tpch_after_load` → `03_constraints` → `verify_tpch` → `04_fk_validation_probe` → `05_sample`）。

### 常用脚本

| 脚本 | 作用 |
|---|---|
| `scripts/_env.sh` | 公共配置（容器、镜像 digest、密码、库名、金表清单），被其他脚本 source |
| `scripts/ob_up.sh` | 幂等启动容器、等待 boot success、确保 root@test 密码 |
| `scripts/run_sql.sh [-t sys] [-D 库\|-] [-S] [-f] [-o 日志] <sql>` | 运行 SQL 文件，输出写 `logs/` 同名 .log；`-S` 走容器内 socket；`-f` 出错继续（退出码恒 0，看 ERROR 行） |
| `scripts/ob_sql.sh [test\|sys]` | 交互式 obclient |
| `scripts/copy_tpch_data.sh` | 把 8 个 txt 拷进容器 `/root/tpch` 并核对行数与 CR 数 |
| `scripts/awk_checksums.sh` | 宿主机 awk 直读原始 txt 算校验和（独立交叉验证） |
| `scripts/load_tpch.sh` | 从空库一键导入（见上） |
| `scripts/reset_tpch.sh --yes` | 按外键逆序 DROP 8 张金表后调用 load_tpch.sh；若有副本外键指向金表则中止；不 DROP DATABASE、不动 eNN_ 副本（实测 162 s） |
| `scripts/clean_copies.sh [--keep eNN_]... [--dry-run]` | 按外键依赖逆序删除所有 `eNN_` 副本表与视图；保留表被阻断时整体中止 |
| `scripts/check_gold.sh [--save]` | 以 `sql/exp02/verify_tpch.sql` 为口径与 `sql/exp02/gold_baseline.tsv` 逐项比对 |

### 约定提醒
- 8 张金表 P1 之后不得改；实验改数据/结构一律用 `eNN_<表名>` 副本，阶段末 `bash scripts/clean_copies.sh` 清场。
- 停容器用 `docker stop -t 120 oblab`，起用 `bash scripts/ob_up.sh`；**不要 `docker rm` / `docker volume rm`**。
- 写 `.sh/.sql` 必须 LF；在 Git Bash 里检查 CR 要用 `grep -U` 或 `awk -v BINMODE=1`。

## 第 9 章事务实验（P4）复现

多会话实验由 `scripts/txn_harness.py`（编排器）执行 `scripts/txn_scenarios.py`（步骤表）；单会话实验仍用 `run_sql.sh`。

```bash
cd "/c/Users/28641/Desktop/大三上/数据库系统原理/Experiment/lab"
python -m venv .venv && ./.venv/Scripts/python.exe -m pip install -r requirements.txt   # PyMySQL 1.2.4；.venv 不入库

bash scripts/run_sql.sh sql/exp09/t0_setup.sql                 # 建 e09_supplier/customer/part/nation 副本并与金表核对
bash scripts/run_sql.sh -f sql/exp09/t1_check_update_err.sql   # 单会话：T1、T5、T6、T7 语法、T10 锁语法（*_err.sql 用 -f）
./.venv/Scripts/python.exe scripts/txn_harness.py --list       # 列出全部多会话场景
./.venv/Scripts/python.exe scripts/txn_harness.py --all        # 全部跑一遍（约 3 分钟）；或只跑指定场景名
bash scripts/run_sql.sh sql/exp09/t11_deadlock_history.sql     # 死锁历史（跑完死锁场景之后）
bash scripts/clean_copies.sh                                   # 收尾：删除 e09_ 副本
```

- harness 每个场景输出 `logs/exp09/<场景>.md`（时序表 + 人工复现步骤）、`.log`（原始结果）和 `sql/exp09/<场景>_session1.sql` 等（两三个终端人工复现用）；场景开头按金表重置用到的 e09_ 行，结束时所有会话 ROLLBACK 并断开。
- 连接一律 `autocommit=True`，事务显式 `START TRANSACTION`；持锁方先 `SET ob_query_timeout = 120000000`。
- `t7_global_isolation` 会临时修改租户级 `GLOBAL transaction_isolation` 并在场景内恢复（teardown 再兜底一次）。

## 第 5 章 JDBC 实验（P5）复现

前提：JDK 21（`java`、`javac` 在 PATH 中）；能访问 Maven Central。JVM 固定 `-Xmx256m` 与 UTF-8 输出参数（见 `java/run.sh`）。

```bash
cd "/c/Users/28641/Desktop/大三上/数据库系统原理/Experiment/lab"

bash java/fetch_driver.sh            # 下载 MySQL Connector/J 8.4.0 与 OceanBase Connector/J 2.4.19 到 java/lib/，比对 SHA-1（jar 不入库）
bash java/build.sh                   # javac → java/out/main/；同时写 logs/exp05/t1_env.log、build.log
bash java/run.sh mysql --keep        # 主驱动完整演示 5.0～5.10，日志 logs/exp05/run_mysql_<时间>.log；--keep 保留 e05_ 表
bash scripts/run_sql.sh sql/exp05/verify_after_run.sql   # obclient 复核副本状态与 SQL 审计（需紧接 --keep 运行）
bash scripts/run_sql.sh sql/exp05/verify_queries.sql     # obclient 复核查询与注入对照（只读金表）
bash java/run.sh oceanbase           # 对照驱动（同一程序，只换 URL 前缀）；结束时删除 e05_ 表
python scripts/exp05_compare.py      # 两份日志 → logs/exp05/driver_compare.md
bash java/guide/run_guide.sh         # 指导书示例程序原样实测 → logs/exp05/guide_example.log
bash scripts/clean_copies.sh --dry-run && bash scripts/check_gold.sh
```

- 连接参数只在 `java/db.properties`（`root@test`，密码沿用 ENV.md）；`run.sh` 的日志首行对密码打码。
- `run.sh mysql --steps=5.1,5.7` 可只跑部分步骤；`run.sh` 的 classpath 用 `;` 分隔（Windows 版 java）。
- 程序只写 `e05_` 副本：`e05_customer`、`e05_batch`、`e05_fk_parent`、`e05_fk_child`（`run_guide.sh` 另用 `e05_customer_t1` 并自行删除）；会话级 `SET` 均在用例结束时改回，不改 GLOBAL。

## 第 7 章物理设计实验（P6）复现

```bash
cd "/c/Users/28641/Desktop/大三上/数据库系统原理/Experiment/lab"
bash scripts/run_sql.sh -f sql/exp07/t1_tablespace_err.sql            # 表空间（预期报错）；sys 租户：-t sys -f t1_tablespace_sys_err.sql
bash scripts/run_sql.sh sql/exp07/t2a_guide_example.sql               # 依次 t2a → t2b(-f) → t2c → t2e(-f) → t2f → t2d → t2g → t2h
./.venv/Scripts/python.exe scripts/txn_harness.py --scenarios exp07_scenarios --chapter exp07 --all   # 分区 DDL 与持锁事务（可选）
bash scripts/run_sql.sh sql/exp07/t3a_index_create.sql                # 依次 t3a → t3b → t3g → t3h → t3c(-f) → t3d → t3d2(-f) → t3e(-f) → t3f(-f)
bash scripts/run_sql.sh sql/exp07/t4a_part_index.sql                  # 依次 t4a → t4b → t4c(-f) → t4d → t4e(-f)
python sql/exp07/timing/gen_timing.py                                 # 生成计时 SQL；每组：bash sql/exp07/timing/run_timing.sh sql/exp07/timing/<组>.sql
python sql/exp07/timing/parse_timing.py                               # → logs/exp07/timing_summary.md
bash scripts/clean_copies.sh && bash scripts/check_gold.sh
```

- 顺序有依赖：t2h 建出 `e07_orders` 供 T3 使用；t2c 建出 `e07_orders_y` 供 T2.4、T4 使用；计时组 t731～t733 要在 t3a 之后、t3e 之前跑，t734 要在 t3d 之后、t3e 之前跑，t741 / t742 在 t4a 之后、t4e 之前跑。
- 计时文件开头会 `ALTER SYSTEM FLUSH PLAN CACHE`（只清 test 租户的计划缓存）；t3g / t3h 也会清。

## 第 8 章查询优化实验（P7）复现

```bash
cd "/c/Users/28641/Desktop/大三上/数据库系统原理/Experiment/lab"
bash scripts/run_sql.sh sql/exp08/t0_stats_before.sql          # 金表统计信息现状（只读）
bash scripts/run_sql.sh sql/exp08/t0_stats_compare.sql         # e08_customer / e08_nation：有无统计信息对照
bash scripts/run_sql.sh sql/exp08/t0_gather_gold_stats.sql     # 收集 8 张金表统计信息（P7 起保留）
bash scripts/run_sql.sh sql/exp08/t0_copies.sql                # e08_lineitem（去主键）/ e08_supplier（去主键）/ e08_orders
# 依次：t21 → t21_save_json.sh → t21b → t22 → t231 → t231b（再 bash sql/exp08/t231b_run_noc.sh）→ t232 → t232b → t233
#       → t233f → t233g(-f) → t234 → t234b → t235a → t235b → t236 → t236d → t237 → t238（顺序有依赖：各节在 e08_lineitem 上增删索引）
python sql/exp08/timing/gen_timing.py                          # 生成全部计时组；每组：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/<组>.sql
python sql/exp08/timing/parse_timing.py                        # → logs/exp08/timing_summary.md
bash scripts/clean_copies.sh && bash scripts/check_gold.sh     # 金表统计信息保留
```

- 计时组与 SQL 小节的对应：T822/T823 在 t22 之后；T831/T832 在 t231 之后、t232 之前；T833～T836 在 t232 之后；T837 在 t233 之后；T838/T839 在 t233g 之后；T8341/T8342 任意时刻（只读金表）；T8351 在 t235a 之后、T8352 在 t235b 之后；T8361/T8362 在 t236 之后（T8362 约 10 分钟，后台运行）；T8363～T8381 在 t238 之前副本仍在时。
- 每个计时文件开头 `ALTER SYSTEM FLUSH PLAN CACHE`（只清 test 租户）；重跑同一组时旧日志自动改名为 `*.superseded.log`。

## 第 6 章物理文件与日志实验（P8）复现

```bash
cd "/c/Users/28641/Desktop/大三上/数据库系统原理/Experiment/lab"
bash scripts/run_sql.sh -t sys sql/exp06/t0_state.sql && bash scripts/run_sql.sh sql/exp06/t0_state_test.sql   # 原值与日志盘
bash sql/exp06/sh_run.sh -n t1_log_dir "T1-①" 'cd /root/ob/log && ls -l --time-style=full-iso'               # 容器命令一律经 sh_run.sh 留证
bash scripts/run_sql.sh -t sys sql/exp06/t1_log_params.sql
bash sql/exp06/t3a_run.sh                                           # 系统级 sql.*:debug 只开几秒，脚本内立即恢复 WDIAG（中断时 trap 也会恢复）
bash sql/exp06/t3_grep.sh t3a_grep logs/exp06/t3a_sys_level_query.log
bash scripts/run_sql.sh sql/exp06/t3b_session_stmt_level.sql && bash sql/exp06/t3_grep.sh t3b_grep logs/exp06/t3b_session_stmt_level.log
bash scripts/run_sql.sh -f sql/exp06/t4a_err_sql_err.sql            # 之后 t4b_audit（test）/ t4b_audit_sys（-t sys）/ t4d_audit_visibility / t4e_show_trace
bash scripts/run_sql.sh -f sql/exp06/t5_slow_sql_err.sql && bash sql/exp06/t5_grep.sh
bash scripts/run_sql.sh -t sys sql/exp06/t6a_log_disk_params_sys.sql
bash sql/exp06/t6_palf_stats.sh -n t6_palf_baseline "基线"           # PALF 慢写分布（可带 UTC 窗口参数）
bash scripts/run_sql.sh sql/exp06/t6b_redo_single_txn.sql            # A：建 e06_redo_test，一事务 1 万行
bash sql/exp06/t6c_row_inserts.sh txn 2000001                         # B：1 万条单行 INSERT 同一事务
bash sql/exp06/t6c_row_inserts.sh auto 3000001                        # C：逐条自动提交（约 4.5 分钟）
bash scripts/run_sql.sh sql/exp06/t6d_minor_freeze.sql               # MINOR FREEZE 前后
bash sql/exp06/t6e_recycle.sh                                         # 受控写入 e06_fill，跨过 80% 后停写并观察回收（85% 硬停止）
bash sql/exp06/t6f_major_run.sh                                       # 可选：删 e06_fill → sys 发起 MAJOR FREEZE → 轮询 → 结果（先确认宿主空闲内存 > 1 GB）
bash scripts/clean_copies.sh && bash scripts/run_sql.sh -t sys sql/exp06/t7_final_state_sys.sql && bash scripts/run_sql.sh sql/exp06/t7_final_state_test.sql && bash scripts/check_gold.sh
```

- 写入类步骤前后都会快照 `GV$OB_LOG_STAT / GV$OB_UNITS`；test 日志盘超过 90% 必须停写并 `ALTER SYSTEM MINOR FREEZE`（本次全程 ≤ 80.17%）。不删除、不移动任何日志或数据文件；不开启归档；不执行 `kill -41/-42`。
- 日志时间戳是 UTC；按 trace_id grep 时查 `observer.log*` 并尽快执行（历史文件名额 4 个、各类共用）。

## 实验报告构建（P9）

报告源文件在 `report/src/`（`ch01.md`～`ch09.md`、`appA.md`、`appB.md`），封面信息、章顺序与版式变量在 `report/meta.json`，校徽 `report/assets/logo.jpeg` 取自课程给的封面样例。生成物在 `report/out/`（不入库）。

```bash
cd "/c/Users/28641/Desktop/大三上/数据库系统原理/Experiment/lab"
python report/build_report.py --chapters 3 --out report/out/样章-第3章.docx   # 样章：封面 + 目录 + 第 3 章
python report/build_report.py                                                # 全书 → report/out/数据库系统原理实验报告-2024212936-刘文涛.docx
python report/build_report.py --chapters 3 --html-only                       # 只生成 report/out/report.html
python report/check_report.py --chapters 3                                   # 自查 → logs/report/check_ch03.log；不带参数查全书
python report/check_report.py --chapters 1,2,3,A --no-log                    # 只读复核：只打印，不改写已提交的日志
python report/check_report.py --final                                        # 终稿自查（只查全书；先构建全书）→ logs/report/check_all_final.log
python report/selftest_final.py                                              # --final 的自测（临时目录中构建两份 docx，约 4 分钟）→ logs/report/check_final_selftest.log
DOCX_RPC_TIMEOUT=300 python report/build_report.py                           # 宿主内存紧张、全书转换报"连接超时"时用
```

- **可选截图**：`![图注](shot?:S9-2)`。文件存在时与 `shot:` 完全相同（编号、图注、缩放表）；不存在时整张图连同图注都不生成、不占编号、不进缺图清单。正文不得用 `[[图:…]]` 引用可选截图（构建直接报错）；必选截图（`shot:`）则必须被正文引用（自查失败项）。第 9 章每个多窗口场景只有主截图是必选，其余窗口的截图是可选，排在主截图之后，图注里的"同上"只指向主截图。
- **心得（N.7）的两种状态**：待改写（标题带【待本人改写】、节首有"以下为素材要点……"提示行）或已改写（标记与提示行都删除，标题为"N.7 实验总结"）。改写时在 `report/src/chNN.md` 里直接把要点改成自己的段落，**标题里的标记和提示行要一起删**；只删一半自查会失败。
- **`--final`** 在全书检查之外再要求：①必选截图缺图为 0；②9 章都已改写且每章 N.7 不少于 200 字；③改写检查——把初稿 `67206ec` 各章 N.7 的要点行（去列表符号、粗体与空白）与当前 N.7 比对，某章 ≥ 30% 的要点原样保留即判"疑似未改写"；④解包全书 docx：须晚于全部源文件、`meta.json` 与嵌入的截图，`document.xml`、页脚与 `docProps/*` 中不得有本机路径、密码、过程用语、待改写标记、提示行和"截图待补"。所以终稿顺序是**先构建全书、再跑 `--final`**。
- `DOCX_RPC_TIMEOUT`：转换脚本对本地文档服务的单次请求超时写死为 30 s，宿主空闲内存只有几百 MB 时全书的插入步骤会超时；设置后构建脚本在子进程里于运行时放宽该默认值（不改插件文件，转换与出门校验不变）。`REPORT_SRC` / `REPORT_SHOTS` / `REPORT_OUT` 只供自测脚本把源文件、截图与输出指向临时目录，平时不要设置。

- 构建输出末尾打印截图缩放表（编号 / 原宽 / 缩放），缩放 < 40%（`meta.json` 的 `limits.small_shot_scale`）的列为"过小截图"；统计与缩放表写入 `report/out/build_stats.json`。
- 自查的数字溯源：章查 `notes/expNN.md` 与 `logs/expNN/`；附录查 `meta.json` 中该部分的 `sources`；句子明确引用其他章（"第 N 章…"或"见 N.x"）时，本章找不到的数字可到被引用章溯源，日志标"跨章：expNN"。N.7 心得中溯源不到的数字只输出 `[提示]`（请本人确认），不判失败。
- 自查的跨章引用：正文中的"见 N.x / 见 N.x.y"、"N.6 第 k 条"、手写的"表 N-k / 图 N-k"必须指向存在的标题、勘误条目或图表；全书模式下无效即失败，只查部分章时指向范围外章节的只告警。

- 管线：`src/*.md` →（`build_report.py` 内置的 Markdown 子集转换器，不依赖 pandoc / python-docx / markdown 库）→ 单个 `report/out/report.html` → WorkBuddy `workbuddy-docx` 插件的 `convert_doc.py`（传 `--require-page-furniture --require-toc`）→ docx。转换依赖 WorkBuddy 桌面端的本地文档服务；脚本默认取插件缓存中版本最新的 `convert_doc.py`，可用环境变量 `DOCX_CONVERTER` 指定。转换脚本会在 `docProps/custom.xml` 写入 AIGC 标识，保持原样。
- 源文件语法见 `build_report.py` 文件头。要点：`表题：标题 {#标签 w=列宽%…}` 紧接管道表格；截图写 `![图注](shot:S3-1)`，按编号取 `evidence/screenshots/expNN/S3-1.png`（绝对路径嵌入，宽度 ≤ 550 px），文件不存在时生成虚线框占位"【截图待补：编号 目的】"并在构建输出末尾列出缺图；日志节选写 ```` ```text src=logs/… lines=a-b ```` 且块体留空，构建时按行号原样取行并在块下注明来源；图表引用写 `[[图:S3-1]]`、`[[表:标签]]`，编号（图 N-k、表 N-k）由脚本生成。
- 已知的转换引擎行为（均已在脚本中处理）：`<pre>` 字体被写死为 monospace，代码块改用单格表格 + 每行一个 `<p class="code">`（Consolas 9 磅）；`&nbsp;` / U+00A0 会被删除，只用普通空格，代码空行用全角空格 U+3000 占位；`<caption>` 的样式被忽略（固定灰色），表题改为表前段落；`body` 上的 `line-height` 会被换算成每个代码行的段前段后间距，所以行距只写在各类段落上；表格后的第一段固定有 12 磅段前距。
- 转换脚本自带的出门校验 C-1 会把含 `<`、`>`、`&` 的段落误报为"丢段"（它对 HTML 做了实体反转义，对 docx 文本没有）。`build_report.py` 只在"唯一的问题是 C-1"时，用同一个特征提取函数对反转义后的 docx 文本逐段复核，真正缺失 0 段才放行；其他校验项（目录、分节、页码重起、标题样式）失败一律报错退出。
- 数字溯源找不到出处的派生数字，在 `report/check_allow.tsv` 写明算式。
- **只改 `report/src/` 与 `meta.json`，不要在 Word 里改生成的 docx**——下次构建会整份覆盖。Word 打开后右键目录 → 更新域 → 更新整个目录，再另存为 PDF。

### 版面细节（构建时自动处理，不改 `report/src`）

- **中文引号**：生成 HTML 时把段落、列表项、h3、表格单元格、表题、图注、缺图占位框里的直双引号成对换成“”。代码框与行内代码不动；一个文本单元内直引号为奇数个时整单元不换；一对引号只在"引号内有汉字，或引号外最近的非空白字符是汉字 / 中文标点"时替换。未替换的位置与"只因中文标点 / 隔空格的汉字才判为中文语境"的位置都写入 `logs/report/quotes_skipped.log`。源文件里照旧写直引号即可。
- **与下段同页**：转换器生成 docx 后，`build_report.py` 用 `zipfile` + 正则给 `word/document.xml` 里三类段落加 `<w:keepNext/>`——图片段落（及缺图占位框）、表题段落、以"："结尾且后面紧跟表格 / 代码框的引导段。插入位置遵守 `w:pPr` 的子元素顺序；改完复核段落数、表格数、图片数不变且 XML 可解析，否则保留转换器原件并报错。各类计数写入 `build_stats.json` 的 `keep_next`。

### Word 导出与逐页检查

```powershell
# 在 PowerShell（pwsh 7）里直接运行，不要从 Bash / Python 间接调用；路径都用参数传入
$lab = "C:\Users\28641\Desktop\大三上\数据库系统原理\Experiment\lab"
$name = "数据库系统原理实验报告-2024212936-刘文涛"
& "$lab\report\word_export.ps1" -Docx "$lab\report\out\$name.docx" -Pdf "$lab\report\out\$name.pdf" -Json "$lab\report\out\word_qa.json"
python report/word_qa.py          # 读 word_qa.json → logs/report/word_qa.log（--no-log 只打印）
```

- **先关掉 Word**：脚本发现任何 `WINWORD` 进程就停下（退出码 3），不会结束你的 Word。它在后台（`Visible = false`、不弹窗、不进"最近使用"）打开 docx 的**临时副本**：更新目录与全部域 → 重新分页 → 读总页数与各标题所在页 → 逐个检查图片与图注、表题与表格首行是否同页、二三级标题是否落在页末 → 导出 PDF（为打印优化、按标题建书签、保留文档结构）→ 不保存关闭 → `Quit` 并释放 COM。原 docx 不会被打开或修改。
- `word_qa.py` 输出总页数、各章起始页与页数、跨页清单（硬性项应为 0，单个对象高于一页的单列）、参考项（引导段与代码框分页、首行跨页的长代码框）、PDF 图片下采样清单（PDF 中图片像素宽与截图原宽对照，保留不足 70% 的列出，只报告）。
- `-SkipChecks`：只更新域、分页、导出 PDF，跳过逐页检查（全书约 2 分钟，完整检查约 9 分钟）。
- PDF 图片：Word 导出 PDF 时会把有效分辨率（原宽 ÷ 版面显示宽）高于约 274 ppi 的截图下采样到约 200 ppi，主要影响 2000 px 以上的宽截图。实测在 docx 里加"不压缩文件中的图像"（`doNotAutoCompressPictures`）或"高保真"分辨率设置，导出的 PDF 体积与各图像素宽都不变；需要原图清晰度时，以 docx 为准或重拍窄一些的截图。
- 先构建全书再导出；宿主内存紧张时构建带 `DOCX_RPC_TIMEOUT=300`。全书约 1.5～2 分钟构建、Word 检查与导出约 3～5 分钟（取决于空闲内存）。
- 终稿顺序：构建全书 → `check_report.py --final` → `word_export.ps1` + `word_qa.py` → docx 入库（PDF 默认不入库）。PDF 与 docx 都在 `report/out/`（不入库）；生成的 PDF 只用于检查与提交前预览，最终仍请在 Word 里打开终稿浏览一遍。
