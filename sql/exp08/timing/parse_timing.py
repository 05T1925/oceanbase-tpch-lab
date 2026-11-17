# -*- coding: utf-8 -*-
"""解析 logs/exp08/timing/t8*.log（及同名 .env），生成 logs/exp08/timing_summary.md。

复制自 sql/exp07/timing/parse_timing.py，改动：
- 目录改为 exp08；跳过 *.superseded.log（被推翻、改名保留的旧结果）；
- 审计列多了 plan_id：每个写法列出 r1～r5 用到的 plan_id 与命中缓存次数（is_hit_plan），用来佐证"实际执行的计划"；
- 记录每个写法 r1 的结果行（第一行），便于在汇总表里直接核对等价性（行数 + 校验和）。

- 客户端口径：被测语句回显（含 /* Tnnn-X rK name */ 标记）之后第一条 "N rows in set (x sec)" 的 x
- 服务端口径：日志末尾 GV$OB_SQL_AUDIT 查询结果中同一标记的 elapsed_time / execute_time（微秒）
- r0 为预热，不计入；r1～r5 取中位数
用法：python sql/exp08/timing/parse_timing.py   （在仓库根目录执行）
"""
import glob
import os
import re
import statistics

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LOG_DIR = os.path.join(ROOT, "logs", "exp08", "timing")
OUT = os.path.join(ROOT, "logs", "exp08", "timing_summary.md")

MARK = re.compile(r"/\* (T\d+)-([A-Z]) r(\d+) (\w+) \*/")
# obclient 超过 60 s 时回显为 "(1 min 4.871 sec)"
ROWS = re.compile(r"^(?:(\d+) rows? in set|Empty set) \((?:(\d+) min )?(\d+\.\d+) sec\)")
# 审计行：| mark | plan_id | is_hit_plan | elapsed_time | execute_time | return_rows | plan_type |
AUDIT = re.compile(r"^\| (T\d+)-([A-Z]) r(\d+) (\w+)\s*\|\s*(\d+) \|\s*(\d+) \|\s*(\d+) \|\s*(\d+) \|\s*(\d+) \|\s*(\d+) \|$")
TITLE = re.compile(r"^-- 第 8 章 · 计时组 (\S+)：(.*)$")


def parse(path):
    meta, client, server, names, first_row = {}, {}, {}, {}, {}
    pending = None
    table_lines = 0
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            t = TITLE.match(line)
            if t and "title" not in meta:
                meta["title"] = t.group(2)
            a = AUDIT.match(line)
            if a:
                server[(a.group(2), int(a.group(3)))] = dict(plan_id=int(a.group(5)), hit=int(a.group(6)),
                                                            elapsed=int(a.group(7)), execute=int(a.group(8)),
                                                            rows=int(a.group(9)))
                continue
            m = MARK.search(line)
            if m and not line.startswith("|") and not line.startswith("--"):
                pending = (m.group(2), int(m.group(3)))
                names[m.group(2)] = m.group(4)
                meta["tag"] = m.group(1)
                table_lines = 0
                continue
            if pending and line.startswith("|"):
                table_lines += 1
                if table_lines == 2 and pending[1] == 1:   # 第 1 行是表头，第 2 行是第一行数据
                    first_row[pending[0]] = " / ".join(c.strip() for c in line.strip().strip("|").split("|"))
                continue
            r = ROWS.match(line)
            if r and pending:
                rows = int(r.group(1)) if r.group(1) else 0
                client[pending] = (rows, int(r.group(2) or 0) * 60 + float(r.group(3)))
                pending = None
    envf = path[:-4] + ".env"
    if os.path.exists(envf):
        for line in open(envf, encoding="utf-8"):
            k, _, v = line.rstrip("\n").partition("=")
            meta[k] = v
    return meta, client, server, names, first_row


def fmt_list(xs, scale=1.0, nd=3):
    return " / ".join(f"{x * scale:.{nd}f}" for x in xs)


def main():
    out = [
        "# 第 8 章计时汇总（自动生成：`python sql/exp08/timing/parse_timing.py`）",
        "",
        "> 口径：每组一个 SQL 文件、**同一 obclient 会话**；文件开头 `ALTER SYSTEM FLUSH PLAN CACHE`（只清本租户）；各写法交替执行，r0 预热（不计），r1～r5 正式，取**中位数**。",
        "> - 服务端口径（主）：同一会话末尾查询 `oceanbase.GV$OB_SQL_AUDIT` 的 `ELAPSED_TIME`（微秒，换算为毫秒）；同时列出 r1～r5 的 `plan_id` 与命中计划缓存次数（`is_hit_plan`），佐证实际执行的计划。",
        "> - 客户端口径：obclient `-vvv` 回显的 `(x sec)`（1 ms 精度，含网络往返与结果取回）。",
        "> - \"r1 结果\"是该写法第 1 次正式执行返回的第一行（多为 行数 + 校验和），用于核对等价性。",
        "> - 各组的计划见对应的 EXPLAIN 日志（`logs/exp08/t2*.log`），Hint 是否生效以 `EXPLAIN EXTENDED` 的 `Used Hint:` 段与计划为准。",
        "> - 宿主内存取 Git Bash 的 `/proc/meminfo`（MemFree 即 Windows 可用物理内存）。",
        "",
    ]
    # 按文件名中的组号数值排序（t822 < t839 < t8341），与 notes 小节顺序一致
    paths = sorted((p for p in glob.glob(os.path.join(LOG_DIR, "t8*.log")) if ".superseded." not in p),
                   key=lambda p: int(re.match(r"t(\d+)_", os.path.basename(p)).group(1)))
    for path in paths:
        meta, client, server, names, first_row = parse(path)
        rel = os.path.relpath(path, ROOT).replace("\\", "/")
        out += [
            f"## {meta.get('tag', '?')} · {meta.get('title', '')}",
            "",
            f"- 日志：`{rel}`；开始：{meta.get('start', '?')}；宿主内存：{meta.get('host_mem', '?')}",
            f"- docker stats（开始）：{meta.get('docker_start', '?')}；（结束）：{meta.get('docker_end', '?')}",
            "",
            "| 写法 | r1 结果 | 预热 r0 客户端 s | 正式 r1～r5 客户端 s | 客户端中位数 s | 正式 r1～r5 服务端 ms | **服务端中位数 ms** | plan_id（命中缓存次数） |",
            "|---|---|---|---|---|---|---|---|",
        ]
        medians = {}
        for v in sorted(names):
            formal = [client[(v, r)][1] for r in range(1, 6) if (v, r) in client]
            srv = [server[(v, r)]["elapsed"] for r in range(1, 6) if (v, r) in server]
            pids = sorted({server[(v, r)]["plan_id"] for r in range(1, 6) if (v, r) in server})
            hits = sum(server[(v, r)]["hit"] for r in range(1, 6) if (v, r) in server)
            warm = client.get((v, 0), (None, float("nan")))[1]
            cmed = statistics.median(formal) if formal else float("nan")
            smed = statistics.median(srv) / 1000 if srv else float("nan")
            medians[v] = (cmed, smed)
            res = first_row.get(v, "")
            # GV$OB_SQL_AUDIT 是内存环形队列（ENV §13）：一组跑得太久时，前几轮的审计记录会在文件末尾查询之前被淘汰
            note = "" if len(srv) == 5 else f"（审计只剩 {len(srv)}/5 条，其余已被淘汰；以客户端口径为准）"
            out.append(f"| {v} {names[v]} | {res} | {warm:.3f} | {fmt_list(formal)} | {cmed:.3f} | "
                       f"{fmt_list(srv, 0.001, 2)}{note} | **{smed:.2f}** | {', '.join(map(str, pids))}（{hits}/{len(srv)}） |")
            assert len(formal) == 5 and len(srv) >= 1, f"{rel}: {v} 正式次数 客户端 {len(formal)} 服务端 {len(srv)}"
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
    print("wrote", os.path.relpath(OUT, ROOT).replace("\\", "/"), "groups", len(paths))


if __name__ == "__main__":
    main()
