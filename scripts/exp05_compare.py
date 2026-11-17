#!/usr/bin/env python3
"""exp05_compare.py —— 把两次 JDBC 运行日志（MySQL Connector/J 与 OceanBase Connector/J）的机读汇总拼成对照表。

用法（在 lab/ 下）：
    python scripts/exp05_compare.py                          # 自动取 logs/exp05 下最新的 run_mysql_*.log 与 run_oceanbase_*.log
    python scripts/exp05_compare.py <mysql日志> <oceanbase日志>
输出：logs/exp05/driver_compare.md（只读日志，不连数据库）。
数据来源：日志 [5.9] 节的 "SUMMARY|key|value" 行，以及 [5.6b] 节的异常汇总表（取场景名）。
"""
import glob
import os
import re
import sys

LAB = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOGDIR = os.path.join(LAB, "logs", "exp05")


def latest(pattern):
    files = sorted(glob.glob(os.path.join(LOGDIR, pattern)))
    if not files:
        sys.exit(f"找不到 {pattern}")
    return files[-1]


def parse(path):
    summary, titles, header = {}, {}, ""
    in_sum = in_err = False
    with open(path, encoding="utf-8") as f:
        for i, line in enumerate(f):
            line = line.rstrip("\n")
            if i == 0:
                header = line
            if line.startswith("==== [5.9]"):
                in_sum = True
                continue
            if line.startswith("==== [5.6b]"):
                in_err = True
                continue
            if line.startswith("==== ") and in_err:
                in_err = False
            if in_sum and line.startswith("SUMMARY|"):
                _, k, v = line.split("|", 2)
                summary[k] = v
            if in_err and line.startswith("| E"):
                cols = [c.strip() for c in line.strip("|").split("|")]
                titles[cols[0]] = cols[1]
    return header, summary, titles


def main():
    my = sys.argv[1] if len(sys.argv) > 2 else latest("run_mysql_*.log")
    ob = sys.argv[2] if len(sys.argv) > 2 else latest("run_oceanbase_*.log")
    hm, sm, tm = parse(my)
    ho, so, to = parse(ob)
    rel = lambda p: os.path.relpath(p, LAB).replace("\\", "/")
    out = []
    w = out.append
    w("# 第 5 章 · JDBC 驱动对照：MySQL Connector/J 8.4.0 vs OceanBase Connector/J 2.4.19")
    w("")
    w(f"> 由 `scripts/exp05_compare.py` 从两份运行日志生成，勿手改。同一份程序代码，只有 URL 前缀不同（`jdbc:mysql://` / `jdbc:oceanbase://`）。")
    w(f"> - MySQL Connector/J：`{rel(my)}`  ")
    w(f">   `{hm}`")
    w(f"> - OceanBase Connector/J：`{rel(ob)}`  ")
    w(f">   `{ho}`")
    w("")

    def section(title, keys, note=""):
        w(f"## {title}")
        if note:
            w(note)
        w("")
        w("| 项 | MySQL Connector/J 8.4.0 | OceanBase Connector/J 2.4.19 | 一致 |")
        w("|---|---|---|---|")
        for k in keys:
            a, b = sm.get(k, "（无）"), so.get(k, "（无）")
            if k.startswith("batch.m") and "median=" in a and "median=" in b:
                cnt = lambda x: re.findall(r"(?:stmts|txs|commits)=\d+", x)
                mark = "计时不同（正常）；语句/事务/COMMIT 数 " + ("✔" if cnt(a) == cnt(b) else "✘")
            else:
                mark = "✔" if a == b else "✘ 不同"
            w(f"| `{k}` | {a} | {b} | {mark} |")
        w("")

    section("1 连接与元数据", ["env.drivers", "meta.product", "meta.driver", "meta.user", "server.version", "server.user",
                          "meta.defaultIsolation", "default.isolation", "default.autocommit", "meta.supportsRU",
                          "user_without_tenant", "user_without_tenant.test_pwd"])
    section("2 隔离级别设置", ["iso.ru", "iso.after_ru"], "先设 SERIALIZABLE，再 `setTransactionIsolation(READ_UNCOMMITTED)`。")
    data_keys = [k for k in sm if k.split(".")[0] in ("q1", "q2", "date", "crud", "txn", "rmw", "inject")]
    section("3 业务结果（两驱动应完全一致）", data_keys)

    w("## 4 异常：异常类 / SQLState / ErrorCode")
    w("")
    w("| 编号 | 场景 | MySQL Connector/J | OceanBase Connector/J | SQLState、ErrorCode 一致 | 异常类一致 |")
    w("|---|---|---|---|---|---|")
    ids = sorted({k.split(".")[1] for k in list(sm) + list(so) if k.startswith("err.")})
    for i in ids:
        a, b = sm.get("err." + i, "（无）"), so.get("err." + i, "（无）")
        pa, pb = [x.strip() for x in a.split("/")], [x.strip() for x in b.split("/")]
        same_code = len(pa) == 3 and len(pb) == 3 and pa[1:] == pb[1:]
        same_cls = pa[0] == pb[0]
        cls = lambda p: f"`{p[0].split('.')[-1]}` {p[1]} / {p[2]}" if len(p) == 3 else p[0]
        w(f"| {i} | {tm.get(i) or to.get(i, '')} | {cls(pa)} | {cls(pb)} | {'✔' if same_code else '✘'} | {'✔' if same_cls else '✘'} |")
    w("")

    section("5 批处理 4 档（1000 行，3 次中位数）", [k for k in sm if k.startswith("batch.")],
            "①autocommit 逐条；②一个事务逐条；③executeBatch 不改写；④③+rewriteBatchedStatements=true；④'④+autocommit。")
    path = os.path.join(LOGDIR, "driver_compare.md")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print(f"写入 {rel(path)}（{len(out)} 行）")


if __name__ == "__main__":
    main()
