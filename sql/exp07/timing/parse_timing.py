# -*- coding: utf-8 -*-
"""解析 logs/exp07/timing/t7*.log（及同名 .env），生成 logs/exp07/timing_summary.md。

- 客户端口径：被测语句回显（含 /* Tnnn-X rK name */ 标记）之后第一条 "N rows in set (x sec)" 的 x
- 服务端口径：日志末尾 GV$OB_SQL_AUDIT 查询结果中同一标记的 elapsed_time / execute_time（微秒）
- r0 为预热，不计入；r1～r5 取中位数
用法：python sql/exp07/timing/parse_timing.py   （在仓库根目录执行）
"""
import glob
import os
import re
import statistics

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LOG_DIR = os.path.join(ROOT, "logs", "exp07", "timing")
OUT = os.path.join(ROOT, "logs", "exp07", "timing_summary.md")

MARK = re.compile(r"/\* (T\d+)-([A-Z]) r(\d+) (\w+) \*/")
ROWS = re.compile(r"^(\d+) rows? in set \((\d+\.\d+) sec\)|^Empty set \((\d+\.\d+) sec\)")
AUDIT = re.compile(r"^\| (T\d+)-([A-Z]) r(\d+) (\w+)\s*\|\s*(\d+) \|\s*(\d+) \|\s*(\d+) \|\s*(\d+) \|\s*(\d+) \|$")
TITLE = re.compile(r"^-- 第 7 章 · 计时组 (\S+)：(.*)$")


def parse(path):
    meta, client, server, names = {}, {}, {}, {}
    pending = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            t = TITLE.match(line)
            if t and "title" not in meta:
                meta["title"] = t.group(2)
            a = AUDIT.match(line)
            if a:
                server[(a.group(2), int(a.group(3)))] = (int(a.group(5)), int(a.group(6)))
                continue
            m = MARK.search(line)
            if m and not line.startswith("|") and not line.startswith("--"):
                pending = (m.group(2), int(m.group(3)))
                names[m.group(2)] = m.group(4)
                meta["tag"] = m.group(1)
                continue
            r = ROWS.match(line)
            if r and pending:
                rows = int(r.group(1)) if r.group(1) else 0
                client[pending] = (rows, float(r.group(2) or r.group(3)))
                pending = None
    envf = path[:-4] + ".env"
    if os.path.exists(envf):
        for line in open(envf, encoding="utf-8"):
            k, _, v = line.rstrip("\n").partition("=")
            meta[k] = v
    return meta, client, server, names


def fmt_list(xs, scale=1.0, nd=3):
    return " / ".join(f"{x * scale:.{nd}f}" for x in xs)


def main():
    out = [
        "# 第 7 章计时汇总（自动生成：`python sql/exp07/timing/parse_timing.py`）",
        "",
        "> 口径：每组一个 SQL 文件、**同一 obclient 会话**；各写法交替执行，r0 预热（不计），r1～r5 正式，取**中位数**。",
        "> - 服务端口径（主）：同一会话末尾查询 `oceanbase.GV$OB_SQL_AUDIT` 的 `ELAPSED_TIME`（微秒，换算为毫秒）。",
        "> - 客户端口径：obclient `-vvv` 回显的 `(x sec)`（1 ms 精度，含网络往返与结果取回）。",
        "> - 各组的计划见对应的 EXPLAIN 日志（t2h / t3* / t4*），Hint 是否生效以计划为准。",
        "",
    ]
    for path in sorted(glob.glob(os.path.join(LOG_DIR, "t7*.log"))):
        meta, client, server, names = parse(path)
        rel = os.path.relpath(path, ROOT).replace("\\", "/")
        out += [
            f"## {meta.get('tag', '?')} · {meta.get('title', '')}",
            "",
            f"- 日志：`{rel}`；开始：{meta.get('start', '?')}；宿主内存：{meta.get('host_mem', '?')}",
            f"- docker stats（开始）：{meta.get('docker_start', '?')}；（结束）：{meta.get('docker_end', '?')}",
            "",
            "| 写法 | 结果行数 | 预热 r0 客户端 s | 正式 r1～r5 客户端 s | 客户端中位数 s | 正式 r1～r5 服务端 ms | **服务端中位数 ms** |",
            "|---|---|---|---|---|---|---|",
        ]
        medians = {}
        for v in sorted(names):
            formal = [client[(v, r)][1] for r in range(1, 6) if (v, r) in client]
            srv = [server[(v, r)][0] for r in range(1, 6) if (v, r) in server]
            rows = client.get((v, 1), (None,))[0]
            warm = client.get((v, 0), (None, float("nan")))[1]
            cmed = statistics.median(formal) if formal else float("nan")
            smed = statistics.median(srv) / 1000 if srv else float("nan")
            medians[v] = (cmed, smed)
            out.append(f"| {v} {names[v]} | {rows} | {warm:.3f} | {fmt_list(formal)} | {cmed:.3f} | "
                       f"{fmt_list(srv, 0.001, 2)} | **{smed:.2f}** |")
            assert len(formal) == 5 and len(srv) == 5, f"{rel}: {v} 正式次数 客户端 {len(formal)} 服务端 {len(srv)}"
        vs = sorted(medians)
        if len(vs) >= 2:
            base = vs[0]
            ratios = []
            for v in vs[1:]:
                s = medians[v][1] / medians[base][1] if medians[base][1] else float("nan")
                ratios.append(f"{v}/{base} = {s:.2f}×")
            out += ["", "服务端中位数比值：" + "；".join(ratios)]
        out.append("")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out))
    print("wrote", os.path.relpath(OUT, ROOT).replace("\\", "/"))


if __name__ == "__main__":
    main()
