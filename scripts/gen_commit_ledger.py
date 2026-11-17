#!/usr/bin/env python3
"""生成 docs/04-提交台账.md（提交台账）。

用法（仓库根目录）：python scripts/gen_commit_ledger.py
- 数据来源：git log（时间、提交信息、文件数、增删行数）+ docs/提交说明.tsv（每个提交的中文说明，审查窗口维护）
- 角色/阶段/类型按提交信息前缀自动区分：
    P<n>[b]: …  → 执行窗口；review: … → 审查窗口；evidence: … → 用户截图（他人代提交）
- 台账中"## 4 推送记录"及其后的内容为手工维护，重新生成时原样保留
只用标准库；由审查窗口在每次审查后运行。
"""
import pathlib
import re
import subprocess
import sys
from collections import OrderedDict

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "04-提交台账.md"
NOTES = ROOT / "docs" / "提交说明.tsv"
PUSH_HDR = "## 4 推送记录"

CHAPTER = {"P1": "第 2 章（工程）", "P1b": "第 1、2 章", "P2": "第 3 章", "P3": "第 4 章", "P4": "第 9 章",
           "P5": "第 5 章", "P6": "第 7 章", "P7": "第 8 章", "P8": "第 6 章", "P9": "报告"}


def git(*args):
    r = subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True)
    if r.returncode != 0:
        sys.exit(r.stderr.decode("utf-8", "replace"))
    return r.stdout.decode("utf-8", "replace")


def load_notes():
    notes = {}
    if NOTES.exists():
        for line in NOTES.read_text(encoding="utf-8").splitlines()[1:]:
            if "\t" in line:
                h, n = line.split("\t", 1)
                notes[h.strip()] = n.strip()
    return notes


def commits():
    raw = git("log", "--reverse", "--date=format:%Y-%m-%d %H:%M",
              "--format=\x1e%h\x1f%ad\x1f%s", "--numstat")
    out = []
    for block in raw.split("\x1e")[1:]:
        head, _, body = block.partition("\n")
        h, d, s = head.split("\x1f")
        files = ins = dels = 0
        for ln in body.splitlines():
            parts = ln.split("\t")
            if len(parts) == 3:
                files += 1
                ins += int(parts[0]) if parts[0].isdigit() else 0
                dels += int(parts[1]) if parts[1].isdigit() else 0
        out.append(dict(hash=h, date=d, subject=s, files=files, ins=ins, dels=dels))
    return out


def classify(c):
    s = c["subject"]
    m = re.match(r"(P\d+b?):\s*(.*)", s)
    if m:
        stage = m.group(1)
        if re.search(r"\binit\b", s):
            kind = "仓库初始化"
        elif re.search(r"no longer|\bfix", s, re.I):
            kind = "工具修复"
        else:
            kind = "阶段交付"
        return "执行窗口", stage, kind
    m = re.match(r"review:\s*(P\d+b?)", s)
    if m:
        return "审查窗口", m.group(1), ("补审" if "addendum" in s else "审查通过 + 文档修订")
    if s.startswith("review:"):
        return "审查窗口", "—", "文档修订"
    if s.startswith("evidence:"):
        return "用户", "截图", "截图证据（代提交）"
    if s.startswith("docs:"):
        return "审查窗口", "—", "文档"
    return "其他", "—", "其他"


def main():
    notes = load_notes()
    cs = commits()
    for c in cs:
        c["role"], c["stage"], c["kind"] = classify(c)
    # 每个执行阶段的最后一个"阶段交付"标为收尾
    last = {}
    for i, c in enumerate(cs):
        if c["role"] == "执行窗口" and c["kind"] == "阶段交付":
            last[c["stage"]] = i
    for st, i in last.items():
        cs[i]["kind"] = "阶段收尾"
    for c in cs:
        if c["role"] == "执行窗口" and c["kind"] == "阶段交付":
            c["kind"] = "阶段中间提交"

    # 按阶段汇总
    summ = OrderedDict()
    for c in cs:
        key = c["stage"]
        d = summ.setdefault(key, dict(exe=0, rev=0, other=0, files=0, ins=0, dels=0, reviewed=False))
        if c["role"] == "执行窗口":
            d["exe"] += 1
        elif c["role"] == "审查窗口":
            d["rev"] += 1
            if c["kind"].startswith("审查通过"):
                d["reviewed"] = True
        else:
            d["other"] += 1
        d["files"] += c["files"]; d["ins"] += c["ins"]; d["dels"] += c["dels"]

    head = git("rev-parse", "--short", "HEAD").strip()
    L = []
    L.append("# 提交台账（自动生成，勿手改第 1～3 节）")
    L.append("")
    L.append(f"> 生成：`python scripts/gen_commit_ledger.py`；截至提交 `{head}`，共 {len(cs)} 个提交。"
             "中文说明来自 `docs/提交说明.tsv`（审查窗口每次审查后补充）；第 4 节\"推送记录\"手工维护，重新生成时保留。")
    L.append("> 台账本身所在的提交会在下一次生成时出现。")
    L.append("")
    L.append("## 1 角色与类型约定")
    L.append("")
    L.append("| 提交信息前缀 | 角色 | 类型 | 说明 |")
    L.append("|---|---|---|---|")
    L.append("| `P<n>: …` / `P1b: …` | 执行窗口 | 仓库初始化 / 阶段中间提交 / 阶段收尾 / 工具修复 | 按任务卡干活的窗口；每个阶段最后一个交付提交标为\"阶段收尾\"，审查以它为准 |")
    L.append("| `review: P<n> …` | 审查窗口 | 审查通过 + 文档修订 / 补审 | 审查结论写在 `docs/审查记录.md`；只改 docs/（以及本台账脚本） |")
    L.append("| `evidence: …` | 用户 | 截图证据（代提交） | 用户本人拍的截图与清单勾选，由当时在场的窗口单独代提交，不与阶段交付混在一起 |")
    L.append("")
    L.append("## 2 按阶段汇总")
    L.append("")
    L.append("| 阶段 | 对应报告章 | 执行提交 | 审查提交 | 其他 | 文件变更 | 增 / 删行 | 审查状态 |")
    L.append("|---|---|---|---|---|---|---|---|")
    for st, d in summ.items():
        status = "✅ 已通过" if d["reviewed"] else ("—" if st in ("截图", "—") else "⏳ 待审查")
        L.append(f"| {st} | {CHAPTER.get(st, '—')} | {d['exe']} | {d['rev']} | {d['other']} | {d['files']} | +{d['ins']} / −{d['dels']} | {status} |")
    L.append("")
    L.append("## 3 逐条提交记录（时间正序）")
    L.append("")
    L.append("| # | 提交 | 时间 | 角色 | 阶段 | 类型 | 中文说明 | 原始提交信息 | 文件 | 增 / 删 |")
    L.append("|---|---|---|---|---|---|---|---|---|---|")
    for i, c in enumerate(cs, 1):
        note = notes.get(c["hash"], "（待审查窗口补充）")
        subj = c["subject"].replace("|", "\\|")
        L.append(f"| {i} | `{c['hash']}` | {c['date']} | {c['role']} | {c['stage']} | {c['kind']} | {note} | {subj} | {c['files']} | +{c['ins']} / −{c['dels']} |")
    L.append("")

    tail = None
    if OUT.exists():
        old = OUT.read_text(encoding="utf-8")
        k = old.find(PUSH_HDR)
        if k >= 0:
            tail = old[k:]
    if tail is None:
        tail = (PUSH_HDR + "\n\n"
                "> 手工维护。约定：只在某阶段审查通过、审查提交完成后推送；审查窗口给出推送命令，用户在自己的终端执行；执行窗口不 push、不改 remote。\n\n"
                "| 日期 | 远端 | 分支 | 推送到的提交 | 推送人 | 说明 |\n"
                "|---|---|---|---|---|---|\n"
                "| — | （尚未配置远端） | master | — | — | — |\n")
    OUT.write_bytes(("\n".join(L) + "\n" + tail).encode("utf-8"))
    missing = [c["hash"] for c in cs if c["hash"] not in notes]
    print(f"wrote {OUT.relative_to(ROOT)}: {len(cs)} commits; 缺中文说明: {missing or '无'}")


if __name__ == "__main__":
    main()
