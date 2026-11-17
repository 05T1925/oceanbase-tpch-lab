# -*- coding: utf-8 -*-
"""解析 logs/exp03/timing/*.log，生成 logs/exp03/timing_summary.md。

- 客户端口径：被测语句回显（含 /* Tnn-X rK name */ 标记）之后第一条 "N rows in set (x sec)" 的 x
- 服务端口径：日志末尾 GV$OB_SQL_AUDIT 查询结果中同一标记的 elapsed_time / execute_time（微秒）
- r0 为预热，不计入；r1～r5 取中位数
用法：python sql/exp03/timing/parse_timing.py   （在仓库根目录执行）
"""
import glob
import os
import re
import statistics

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LOG_DIR = os.path.join(ROOT, "logs", "exp03", "timing")
OUT = os.path.join(ROOT, "logs", "exp03", "timing_summary.md")

MARK = re.compile(r"/\* (T\d+)-([A-Z]) r(\d+) (\w+) \*/")
ROWS = re.compile(r"^(\d+) rows? in set \((\d+\.\d+) sec\)|^Empty set \((\d+\.\d+) sec\)")
AUDIT = re.compile(r"^\| (T\d+)-([A-Z]) r(\d+) (\w+)\s*\|\s*(\d+) \|\s*(\d+) \|\s*(\d+) \|\s*(\d+) \|\s*(\d+) \|$")


def parse(path):
    meta, client, server, names = {}, {}, {}, {}
    pending = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if line.startswith("-- run_timing.sh | start="):
                meta["start"] = line.split("start=")[1].split(" |")[0]
            elif line.startswith("-- host_mem |"):
                meta["host_mem"] = line.split("|", 1)[1].strip()
            elif line.startswith("-- docker_stats |"):
                meta["docker_start"] = line.split("|", 1)[1].strip()
            elif line.startswith("-- docker_stats_end |"):
                meta["docker_end"] = line.split("|", 1)[1].strip()
            a = AUDIT.match(line)
            if a:
                key = (a.group(2), int(a.group(3)))
                server[key] = (int(a.group(5)), int(a.group(6)))
                continue
            m = MARK.search(line)
            if m and not line.startswith("|"):
                pending = (m.group(2), int(m.group(3)))
                names[m.group(2)] = m.group(4)
                meta["tag"] = m.group(1)
                continue
            r = ROWS.match(line)
            if r and pending:
                rows = int(r.group(1)) if r.group(1) else 0
                sec = float(r.group(2) or r.group(3))
                client[pending] = (rows, sec)
                pending = None
    return meta, client, server, names


def fmt_list(xs, scale=1.0, nd=3):
    return " / ".join(f"{x * scale:.{nd}f}" for x in xs)


def main():
    out = [
        "# 第 3 章计时汇总（自动生成：`python sql/exp03/timing/parse_timing.py`）",
        "",
        "> 口径：每组一个 SQL 文件、**同一 obclient 会话**；各写法交替执行，r0 预热（不计），r1～r5 正式，取**中位数**。",
        "> - 客户端口径：obclient `-vvv` 回显的 `(x sec)`（含把结果集取回客户端的时间，不含打印）。",
        "> - 服务端口径：同一会话末尾查询 `oceanbase.GV$OB_SQL_AUDIT` 的 `ELAPSED_TIME`（微秒，换算为毫秒）。",
        "> - 被测语句为原查询（含 ORDER BY），未外包 COUNT；结果行由 `run_timing.sh` 过滤，不写入日志。",
        "> - 计划先在对应 `sql/exp03/qNN_*.sql` 中 EXPLAIN 过，均无\"被约束改写成几乎不做事\"的情况，可比。",
        "",
    ]
    for path in sorted(glob.glob(os.path.join(LOG_DIR, "t*.log"))):
        meta, client, server, names = parse(path)
        rel = os.path.relpath(path, ROOT).replace("\\", "/")
        out += [
            f"## {meta.get('tag', '?')} · `{rel}`",
            "",
            f"- 开始：{meta.get('start', '?')}；宿主内存：{meta.get('host_mem', '?')}",
            f"- docker stats（开始）：{meta.get('docker_start', '?')}；（结束）：{meta.get('docker_end', '?')}",
            "",
            "| 写法 | 结果行数 | 预热 r0 客户端 s | 正式 r1～r5 客户端 s | **客户端中位数 s** | 正式 r1～r5 服务端 ms | **服务端中位数 ms** |",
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
            out.append(
                f"| {v} {names[v]} | {rows} | {warm:.3f} | {fmt_list(formal)} | **{cmed:.3f}** | "
                f"{fmt_list(srv, 0.001, 1)} | **{smed:.1f}** |"
            )
            assert len(formal) == 5, f"{rel}: {v} 正式次数 {len(formal)} != 5"
        vs = sorted(medians)
        if len(vs) >= 2:
            base = vs[0]
            ratios = []
            for v in vs[1:]:
                c = medians[v][0] / medians[base][0] if medians[base][0] else float("nan")
                s = medians[v][1] / medians[base][1] if medians[base][1] else float("nan")
                ratios.append(f"{v}/{base}：客户端 {c:.2f}×，服务端 {s:.2f}×")
            out += ["", "中位数比值：" + "；".join(ratios)]
        out.append("")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out))
    print("wrote", os.path.relpath(OUT, ROOT))


if __name__ == "__main__":
    main()
