#!/usr/bin/env python3
"""报告自查：python report/check_report.py [--chapters 3] [--no-log] [--final [--docx PATH] [--baseline REV]]
输出同时写入 logs/report/check_<范围>.log（--final 为 check_all_final.log；--no-log 时只打印、不改写日志，供只读复核）；
有硬性失败时退出码 1。

检查项（对应报告整合要求的自查清单）：
  1 数字溯源：src 中所有 ≥3 位整数与小数，须在 notes/expNN.md 或 logs/expNN/ 中找到；
    附录没有对应的 expNN，按 meta.json 该部分的 "sources"（如 ENV.md、README.md）查找；
    句子明确引用其他章（"第 N 章…"或"见 N.x"）时，本章找不到的数字允许到被引用章的 notes / logs 中溯源，记为"跨章：expNN"；
    仍找不到的若已在 report/check_allow.tsv 中写明来源（派生数字写算式）记为"已说明"，否则失败；
    例外：N.7 实验总结是本人心得，其中溯源不到的数字只记"提示"、不判失败（请本人确认）
  2 作废说法：按关键词列出命中行，并标注语境（勘误表 / 含"实测""指导书"等）供人工确认
  3 过程用语与敏感信息：必须 0 命中（旧版残留词只允许出现在 N.6 勘误表中）；
    内部术语（INTERNAL_TERMS，如笔记里的"金表"，报告统一写"原表"，见 1.2 的约定）在正文、勘误表与 N.7 中都不得出现，
    唯一的宽限：N.7 仍处于"待改写"（标题带【待本人改写】）时，素材要点中的命中只记"提示"——本人改写后（或 --final）命中即失败
  4 结构：N.1～N.7 齐全且名称正确；N.4 下每个 h3 五要素齐全；【待本人改写】计数；
    图/表编号连续、引用可解析；不引用 S2-10 乱码版；分析段字数；代码行宽与日志节选行数
  5 引用的截图编号都在 evidence/SCREENSHOTS_TODO.md 登记过
  6 跨章引用：正文中的"见 N.x / 见 N.x.y"、"N.6 第 k 条"、手写的"表 N-k / 图 N-k"都要指向存在的标题、勘误条目或图表；
    全书模式下不存在即失败；只查部分章时，指向未纳入本次范围的章的引用只告警（该章可能尚未成文）

截图：必选截图（shot:）必须被正文 [[图:…]] 引用；可选截图（shot?:）不得被引用（构建脚本直接报错），也不要求被引用。
N.7 心得：每章处于两种状态之一——"待改写"（标题带【待本人改写】、节首有"以下为素材要点……"提示行，标记恰 1 处）
  或"已改写"（标记 0 处、标题为"N.7 实验总结"、提示行已删）。不带 --final 时两种都接受；只删了一半判失败。

--final（终稿自查，只能查全书）：在上述检查之外再要求
  ① 缺图清单为空（可选截图不计）；
  ② 9 章都处于"已改写"状态（【待本人改写】0 处，N.7 标题与提示行都已删除），且每章 N.7 正文不少于 FINAL_N7_MIN_CHARS 字；
  ③ 改写检查：取 --baseline 版本（默认 67206ec，即初稿）各章 N.7 的要点行（去掉列表符号、粗体与空白），
     在当前 N.7 正文（同样规整）中逐条查找原样出现的条数；某章 ≥ REWRITE_RATIO 判"疑似未改写"并失败——发现后停下提醒本人，不得代写；
  ④ 解包 docx（默认 report/out/<meta.output_full>，可用 --docx 指定）：docx 须晚于全部源文件、meta.json 与嵌入的截图；
     word/document.xml、页眉页脚与 docProps/* 中不得含本机路径、密码、过程用语、内部术语、阶段编号、【待本人改写】、提示行与"截图待补"。
"""
import argparse
import datetime
import glob
import html
import os
import re
import subprocess
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_report as br  # noqa: E402

ROOT = br.ROOT
H2_NAMES = ["实验目的", "实验环境", "实验内容与要求", "实验步骤与结果", "问题与处理", "与指导书的差异",
            "实验总结【待本人改写】"]
FIVE = [("需求理解",), ("SQL", "命令", "代码", "SQL / 命令"), ("结果",), ("分析",), ("与指导书差异",)]
MARK = "【待本人改写】"
HINT = "以下为素材要点"
REWRITE_BASELINE = "67206ec"      # 初稿（全书各章 N.7 要点的原始版本）
REWRITE_RATIO = 0.30              # 要点行原样保留比例 ≥ 此值 → 疑似未改写
FINAL_N7_MIN_CHARS = 200          # 终稿 N.7 正文最少字数（与 cjk_len 同口径）

PROCESS_WORDS = ["执行窗口", "审查窗口", "规划窗口", "任务卡", "提示语", "预探", "工作报告", "审查记录"]
# 笔记里的内部叫法，读者不懂：报告统一写"原表"（1.2 的约定）。正文、N.6 勘误表与 N.7 都不得出现，命中即失败；
# 唯一宽限：N.7 仍是"待改写"的素材要点时只提示（这些要点会由本人整体改写，不由他人代改）
INTERNAL_TERMS = ["金表"]
SENSITIVE = ["C:/Users", "C:\\Users", "/c/Users", "Users/28641", "ObTest2936"]
RESIDUAL = ["TD-LTE", "openGauss", "SECTOR", "PCI"]
SOFT = ["基线", "notes/", "审查"]
RE_PHASE = re.compile(r"(?<![A-Za-z0-9_])P[1-9][ab]?(?![A-Za-z0-9_])")

ABOLISHED = [
    ("RU 映射为 RC", r"(READ UNCOMMITTED|RU).{0,20}映射|映射(为|成).{0,4}RC|RU\s*≡\s*RC"),
    ("4012 回滚整个事务", r"4012.{0,30}(整个事务|整事务)|回滚整个事务"),
    ("ob_trx_lock_timeout 只对显式事务", r"只对显式事务"),
    ("函数索引不支持", r"函数索引不支持|不支持函数索引|不支持表达式索引"),
    ("表空间能建 / 加密载体", r"表空间能建|加密载体"),
    ("不带 -c 剥掉 Hint", r"剥掉|剥注释|剥离注释"),
    ("syslog 每类保留 4 个", r"每类保留|每类.{0,4}4 个"),
    ("越过 80% 大量回收", r"大量回收"),
    # 数字两侧加边界：避免把 8.334 s、1634 之类的数字误判为作废说法
    ("03-Q4 63 行 / Q11 约 334", r"(?<![\d.])63 行|(?<![\d.])334(?![\d.])"),
    ("白屏部署：面向多机分布式", r"面向多机分布式"),
    ("OB 完全没有表锁", r"完全没有表锁|没有表锁|不支持表锁"),
]
CONTEXT_OK = ("实测", "指导书", "推翻", "预期", "估计", "事先", "最初")


BINARY_EXT = (".png", ".jpg", ".jpeg", ".docx", ".zip", ".jar", ".class")


def _read_files(paths):
    texts = []
    for f in paths:
        if os.path.isdir(f):
            _sub = [x for x in glob.glob(os.path.join(f, "**", "*"), recursive=True) if os.path.isfile(x)]
            texts.extend(_read_files(sorted(_sub)))
        elif os.path.isfile(f) and not f.lower().endswith(BINARY_EXT):
            texts.append(open(f, encoding="utf-8", errors="replace").read())
    return texts


def corpus_for(exp):
    texts = []
    p = os.path.join(ROOT, "notes", f"{exp}.md")
    if os.path.exists(p):
        texts.append(open(p, encoding="utf-8", errors="replace").read())
    texts.extend(_read_files(sorted(glob.glob(os.path.join(ROOT, "logs", exp, "**", "*"), recursive=True))))
    return "\n".join(texts)


def corpus_for_part(part):
    """章：notes/expNN.md + logs/expNN/；附录：meta.json 中该部分的 sources（相对仓库根的文件 / 目录 / 通配符）。"""
    if part.get("exp"):
        return corpus_for(part["exp"]), f"notes/{part['exp']}.md 与 logs/{part['exp']}/"
    srcs = part.get("sources") or []
    own = os.path.abspath(os.path.join(br.SRC, part["file"]))
    files = []
    for pat in srcs:
        for f in sorted(glob.glob(os.path.join(ROOT, pat))):
            if os.path.abspath(f) != own:
                files.append(f)
    return "\n".join(_read_files(files)), "、".join(srcs) or "（未配置 sources）"


RE_CH_MENTION = re.compile(r"第\s*([1-9])\s*章")
RE_SEE = re.compile(r"见\s*([1-9AB]\.\d+(?:\.\d+)?)(?![\d.])")
RE_ERRATA = re.compile(r"(?<![\d.])([1-9])\.6\s*第\s*([\d、，,～~\- ]+?)\s*条")
RE_HAND_NUM = re.compile(r"(?<![\w\[:])(表|图)\s*([1-9AB])-(\d+)(?!\d)")


def sentences(line):
    """按句末标点切句（保留标点），用于"句子明确引用其他章"的判断。"""
    return [s for s in re.split(r"(?<=[。；！？])", line) if s]


def referenced_parts(sent, own_label):
    labels = set(RE_CH_MENTION.findall(sent))
    labels.update(m.split(".")[0] for m in RE_SEE.findall(sent))
    labels.discard(own_label)
    return labels


def load_allow():
    allow = {}
    p = os.path.join(HERE, "check_allow.tsv")
    if os.path.exists(p):
        for ln in open(p, encoding="utf-8"):
            if ln.startswith("#") or not ln.strip():
                continue
            parts = ln.rstrip("\n").split("\t")
            if len(parts) >= 3:
                allow[(parts[0], parts[1])] = parts[2]
    return allow


RE_NUM = re.compile(r"(?<![\w.])(\d+\.\d+|\d{3,})(?![\w.])")


def number_tokens(line, section_nums):
    s = line
    s = re.sub(r"\[\[(图|表):[^\]]+\]\]", " ", s)
    s = re.sub(r"\(shot\??:[^)]+\)", " ", s)
    s = re.sub(r"\{#[^}]*\}", " ", s)
    s = re.sub(r"(logs|sql|evidence|notes)/[\w./-]+", " ", s)
    s = re.sub(r"^#{1,4}\s+[\dA-B]+(\.\d+)*\s", " ", s)            # 标题编号
    s = re.sub(r"(?<![\w.])([1-9AB](?:\.\d+){2,})(?![\w.])", " ", s)  # 多级节号 / 版本号
    out = []
    for m in RE_NUM.finditer(s):
        tok = m.group(1)
        after = s[m.end():m.end() + 3]
        before = s[max(0, m.start() - 3):m.start()]
        if tok in section_nums and ("第" in after or "节" in after or "见" in before or "于" in before):
            continue
        out.append(tok)
    return out


def cjk_len(s):
    s = re.sub(r"\*\*|`", "", s)
    n = len(re.findall(r"[\u3000-\u303f\u4e00-\u9fff\uff00-\uffef]", s))
    n += len(re.findall(r"[A-Za-z0-9_.()=<>'#/+-]+", s))
    return n


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--chapters", help="逗号分隔，如 3；默认全书")
    ap.add_argument("--no-log", action="store_true", help="只打印结果，不改写 logs/report/check_*.log（只读复核用）")
    ap.add_argument("--final", action="store_true", help="终稿自查（只能查全书）：缺图为空、心得已改写、docx 扫描")
    ap.add_argument("--docx", help="--final 扫描的 docx（默认 report/out/<meta.output_full>）")
    ap.add_argument("--baseline", default=REWRITE_BASELINE, help=f"改写检查的基准版本（默认 {REWRITE_BASELINE}）")
    a = ap.parse_args()
    if a.final and a.chapters:
        ap.error("--final 只能查全书，不能与 --chapters 同用")
    meta = br.load_meta()
    chapters = [c.strip() for c in a.chapters.split(",")] if a.chapters else None
    scope = ("ch" + "_".join(c.zfill(2) if c.isdigit() else c for c in chapters) if chapters else "all") + ("_final" if a.final else "")
    lines_out = []
    fails = []

    def out(s=""):
        lines_out.append(s)
        print(s)

    out(f"# check_report | {datetime.datetime.now():%Y-%m-%d %H:%M:%S %z} | 范围：{a.chapters or '全书'}"
        + (" | --final" if a.final else ""))
    for env in ("REPORT_SRC", "REPORT_SHOTS", "REPORT_OUT"):
        if os.environ.get(env):
            out(f"# 注意：{env} 指向临时目录（自测）")
    try:
        parts, blocks_by, refs, todo = br.build_model(meta, chapters)
    except br.BuildError as e:
        out(f"[FAIL] 解析失败：{e}")
        sys.exit(1)
    allow = load_allow()
    section_nums = set()
    for p in meta["parts"]:
        for b in blocks_by[p["label"]]:
            if b["t"] == "h":
                m = re.match(r"([\dAB]+(?:\.\d+)+)\s", b["text"])
                if m:
                    section_nums.add(m.group(1))
    part_by_label = {p["label"]: p for p in meta["parts"]}
    # 跨章引用的目标：全部部分的 h2/h3 编号、各章 N.6 勘误表的条数、全部图表编号
    heads = set(section_nums)
    errata_rows = {}
    for p in meta["parts"]:
        bl = blocks_by[p["label"]]
        k6 = next((k for k, b in enumerate(bl) if b["t"] == "h" and b["level"] == 2
                   and b["text"].startswith(f"{p['label']}.6 ")), None)
        if k6 is not None:
            for b in bl[k6 + 1:]:
                if b["t"] == "h" and b["level"] <= 2:
                    break
                if b["t"] == "table":
                    errata_rows[p["label"]] = len(b["rows"])
                    break
    fig_tab_nums = {b["num"] for p in meta["parts"] for b in blocks_by[p["label"]]
                    if b["t"] in ("fig", "table") and "num" in b}       # 未提供的可选截图没有编号
    corpus_cache = {}

    def corpus_of(label):
        if label not in corpus_cache:
            corpus_cache[label] = corpus_for_part(part_by_label[label])
        return corpus_cache[label]

    def found(tok, corpus):
        return re.search(r"(?<![\d.])" + re.escape(tok) + r"(?![\d])", corpus) is not None

    total_mark = 0
    terms_total = [0, 0]      # 内部术语：[硬性命中, 待改写 N.7 中的提示]
    n7_state = {}             # 章 → "待改写" / "已改写"
    n7_text = {}              # 章 → 当前 N.7 正文行
    all_missing = []          # 必选截图缺图（全书）
    for part in parts:
        L = part["label"]
        src_path = os.path.join(br.SRC, part["file"])
        src_lines = open(src_path, encoding="utf-8").read().split("\n")
        blocks = blocks_by[L]
        out(f"\n## {part['title']}（report/src/{part['file']}）")

        # ---------- 1 数字溯源
        out("\n### 1 数字溯源")
        corpus, corpus_desc = corpus_of(L)
        in_fence = False
        fence_from_file = False
        checked = 0
        unmatched = []
        cross = []
        cache = {}
        for i, ln in enumerate(src_lines, 1):
            st = ln.strip()
            if st.startswith("```"):
                if not in_fence:
                    in_fence = True
                    fence_from_file = "lines=" in st
                else:
                    in_fence = False
                continue
            if in_fence and fence_from_file:
                continue
            if st.startswith("<!--"):
                continue
            for sent in sentences(ln):
                others = None
                for tok in number_tokens(sent, section_nums):
                    checked += 1
                    if tok not in cache:
                        cache[tok] = found(tok, corpus)
                    if cache[tok]:
                        continue
                    if others is None:
                        others = sorted(x for x in referenced_parts(sent, L) if x in part_by_label)
                    hit = next((x for x in others if found(tok, corpus_of(x)[0])), None)
                    if hit:
                        cross.append((i, tok, part_by_label[hit].get("exp") or hit, st[:70]))
                    else:
                        unmatched.append((i, tok, st[:70]))
        out(f"抽取 {checked} 个数字（{len(cache)} 个不同值）；在 {corpus_desc} 中未找到 {len(cross) + len(unmatched)} 处"
            f"（其中跨章溯源 {len(cross)} 处）")
        for i, tok, where, ctx in cross:
            out(f"  [跨章：{where}] 第 {i} 行 {tok}：{ctx}")
        n7s, n7e = section_range(src_lines, f"## {L}.7 ") if str(L).isdigit() else (0, 0)
        for i, tok, ctx in unmatched:
            why = allow.get((L, tok))
            if why:
                out(f"  [已说明] 第 {i} 行 {tok} —— {why}")
            elif n7s <= i < n7e:
                # N.7 是本人心得，可含个人数字（用时、次数等）：只提示、不判失败，请本人确认数字无误
                out(f"  [提示] 第 {i} 行 {tok} 在 {L}.7 心得中，未在本章笔记/日志中找到（不判失败，请本人确认）：{ctx}")
            else:
                out(f"  [FAIL] 第 {i} 行 {tok} 未溯源且未说明：{ctx}")
                fails.append(f"{part['file']}:{i} 数字 {tok} 未溯源")

        # ---------- 2 作废说法
        out("\n### 2 作废说法（人工确认语境）")
        n6 = section_range(src_lines, f"## {L}.6 ")
        hits = 0
        for name, pat in ABOLISHED:
            for i, ln in enumerate(src_lines, 1):
                if re.search(pat, ln):
                    hits += 1
                    ctx = "勘误表" if n6[0] <= i < n6[1] else ("语境含：" + "、".join(w for w in CONTEXT_OK if w in ln) if any(w in ln for w in CONTEXT_OK) else "【语境未标注，需改写】")
                    out(f"  {name} | 第 {i} 行 | {ctx} | {ln.strip()[:90]}")
                    if ctx.startswith("【"):
                        fails.append(f"{part['file']}:{i} 作废说法“{name}”语境未标注")
        if not hits:
            out("  无命中")

        # ---------- 3 过程用语与敏感信息
        out("\n### 3 过程用语与敏感信息")
        bad = 0
        term_hard = term_hint = 0
        r7 = section_range(src_lines, f"## {L}.7 ") if L.isdigit() else (0, 0)
        n7_pending = not a.final and bool(r7[0]) and MARK in src_lines[r7[0] - 1]   # N.7 标题仍带【待本人改写】（--final 不宽限）
        for i, ln in enumerate(src_lines, 1):
            if ln.strip().startswith("<!--"):
                continue
            for w in PROCESS_WORDS + SENSITIVE:
                if w in ln:
                    bad += 1
                    out(f"  [FAIL] 第 {i} 行含“{w}”：{ln.strip()[:80]}")
                    fails.append(f"{part['file']}:{i} 含“{w}”")
            for w in INTERNAL_TERMS:
                k = ln.count(w)
                if not k:
                    continue
                if n7_pending and r7[0] <= i < r7[1]:
                    term_hint += k
                    out(f"  [提示] 第 {i} 行在待改写的 {L}.7 素材要点中含内部术语“{w}” {k} 处"
                        f"（本人改写时写作“原表”；改写后或 --final 时判失败）：{ln.strip()[:60]}")
                else:
                    bad += k
                    term_hard += k
                    out(f"  [FAIL] 第 {i} 行含内部术语“{w}” {k} 处（报告统一写“原表”，见 1.2）：{ln.strip()[:70]}")
                    fails.append(f"{part['file']}:{i} 含内部术语“{w}”")
            if RE_PHASE.search(ln):
                bad += 1
                out(f"  [FAIL] 第 {i} 行含阶段编号 {RE_PHASE.search(ln).group(0)}：{ln.strip()[:80]}")
                fails.append(f"{part['file']}:{i} 含阶段编号")
            for w in RESIDUAL:
                if w in ln and not (n6[0] <= i < n6[1]):
                    bad += 1
                    out(f"  [FAIL] 第 {i} 行含旧版残留词“{w}”（只允许出现在勘误表）")
                    fails.append(f"{part['file']}:{i} 残留词 {w}")
            for w in SOFT:
                if w in ln:
                    out(f"  [warn] 第 {i} 行含“{w}”，请确认措辞：{ln.strip()[:80]}")
        out(f"  硬性命中 {bad} 处（其中内部术语 {term_hard} 处）"
            + (f"；待改写 N.7 中的内部术语提示 {term_hint} 处" if term_hint else ""))
        terms_total[0] += term_hard
        terms_total[1] += term_hint

        # ---------- 4 结构
        out("\n### 4 结构")
        h2 = [b for b in blocks if b["t"] == "h" and b["level"] == 2]
        if L.isdigit():
            want = [f"{L}.{k} {n}" for k, n in enumerate(H2_NAMES, 1)]
            got = [b["text"] for b in h2]
            ok7 = {want[6], f"{L}.7 实验总结"}          # 改写后 N.7 标题去掉标记
            if len(got) != 7 or got[:6] != want[:6] or got[6] not in ok7:
                out(f"  [FAIL] h2 应为 {want}（N.7 改写后为“{L}.7 实验总结”），实际 {got}")
                fails.append(f"{part['file']} h2 不符")
            else:
                out("  h2：N.1～N.7 齐全，名称正确")
        n4 = section_range(src_lines, f"## {L}.4 ")
        h3s = [k for k, b in enumerate(blocks) if b["t"] == "h" and b["level"] == 3]
        five_bad = 0
        seq = 0
        analysis = []
        for idx, k in enumerate(h3s):
            b = blocks[k]
            if not (n4[0] <= b["line"] < n4[1]):
                out(f"  [warn] 第 {b['line']} 行的 h3 不在 {L}.4 下：{b['text']}")
                continue
            seq += 1
            if not b["text"].startswith(f"{L}.4.{seq} "):
                out(f"  [FAIL] h3 编号应为 {L}.4.{seq}：{b['text']}")
                fails.append(f"{part['file']}:{b['line']} h3 编号")
            end = h3s[idx + 1] if idx + 1 < len(h3s) else next(
                (j for j in range(k + 1, len(blocks)) if blocks[j]["t"] == "h" and blocks[j]["level"] <= 2), len(blocks))
            body = blocks[k + 1:end]
            leads = [re.match(r"\*\*([^*]+)\*\*：", x["text"]).group(1) for x in body
                     if x["t"] == "p" and re.match(r"\*\*([^*]+)\*\*：", x["text"])]
            missing = [alts[0] for alts in FIVE if not any(x in leads for x in alts)]
            if missing:
                five_bad += 1
                out(f"  [FAIL] {b['text']} 缺少五要素：{'、'.join(missing)}")
                fails.append(f"{part['file']}:{b['line']} 缺五要素")
            for j, x in enumerate(body):
                if x["t"] == "p" and x["text"].startswith("**分析**："):
                    analysis.append((cjk_len(x["text"][len("**分析**："):]), b["text"], x["line"]))
        out(f"  {L}.4 下 h3：{seq} 个，五要素缺失 {five_bad} 个")
        lim, limk, nk = meta["limits"]["analysis_chars"], meta["limits"]["analysis_chars_key"], meta["limits"]["key_analyses_per_chapter"]
        over = sorted([a_ for a_ in analysis if a_[0] > lim], reverse=True)
        out(f"  分析段字数：{len(analysis)} 段，> {lim} 字的 {len(over)} 段（允许至多 {nk} 段作为关键实验、且 ≤ {limk} 字）")
        for k_, (n, t, ln) in enumerate(over):
            tag = "关键实验" if k_ < nk and n <= limk else "[warn] 超长"
            out(f"    {tag}：{n} 字 | 第 {ln} 行 | {t}")
        cnt = sum(ln.count(MARK) for ln in src_lines)
        total_mark += cnt
        has_hint = any(HINT in ln for ln in src_lines)
        if L.isdigit():
            title7 = h2[-1]["text"] if h2 else ""
            r7 = section_range(src_lines, f"## {L}.7 ")
            n7_text[L] = src_lines[r7[0]:r7[1] - 1] if r7[0] else []
            if cnt == 1 and MARK in title7 and has_hint:
                n7_state[L] = "待改写"
            elif cnt == 0 and title7 == f"{L}.7 实验总结" and not has_hint:
                n7_state[L] = "已改写"
            else:
                n7_state[L] = "不一致"
            ok_mark = n7_state[L] != "不一致"
            why = "" if ok_mark else (f"  [FAIL] 只删了一半：标记 {cnt} 处、N.7 标题“{title7}”、提示行"
                                      f"{'仍在' if has_hint else '已删'}（待改写：标记 1 处在标题且有提示行；已改写：三者都删）")
            out(f"  {MARK}：{cnt} 处；N.7 状态：{n7_state[L]}{why}")
        else:
            ok_mark = cnt == 0 and not has_hint
            out(f"  {MARK}：{cnt} 处" + ("" if ok_mark else "  [FAIL] 附录不得有待改写标记或提示行"))
        if not ok_mark:
            fails.append(f"{part['file']} {MARK} / N.7 状态")
        all_figs = [b for b in blocks if b["t"] == "fig"]
        figs = [b for b in all_figs if not b.get("skip")]          # 实际出现在报告里的图（含已提供的可选图）
        tabs = [b for b in blocks if b["t"] == "table"]
        for kind, arr, pre in (("图", figs, "图"), ("表", tabs, "表")):
            nums = [int(x["num"].split("-")[1]) for x in arr]
            if nums != list(range(1, len(arr) + 1)):
                out(f"  [FAIL] {kind}编号不连续：{nums}")
                fails.append(f"{part['file']} {kind}编号")
        text_all = "\n".join(src_lines)
        unref_f = [f["shot"] for f in figs if not f["optional"] and f"[[图:{f['shot']}]]" not in text_all]
        unref_t = [t["num"] for t in tabs if not t["label"] or f"[[表:{t['label']}]]" not in text_all]
        out(f"  图 {len(figs)} 个、表 {len(tabs)} 个，编号连续；正文未引用的必选图：{unref_f or '无'}；未引用的表：{unref_t or '无'}")
        if unref_f:
            out(f"  [FAIL] 必选截图必须被正文引用：{unref_f}")
            fails.append(f"{part['file']} 必选截图未被引用 {unref_f}")
        opt = [f for f in all_figs if f["optional"]]
        if opt:
            out(f"  可选截图 {len(opt)} 个（不要求引用）：已提供 {[f['shot'] for f in opt if not f.get('skip')] or '无'}；"
                f"未提供、不生成 {[f['shot'] for f in opt if f.get('skip')] or '无'}")
        if "乱码" in text_all:
            out("  [FAIL] 引用了 S2-10 乱码版")
            fails.append(f"{part['file']} 乱码版截图")
        stats = {"h2": 0, "h3": 0, "code": 0, "tables": 0, "figs": 0, "images": 0, "toc_entries": 0, "missing": [], "warn": []}
        br.render_blocks(part, blocks, refs, 1, meta, stats)
        for w in stats["warn"]:
            out(f"  [warn] {w}")
        out(f"  代码块 {stats['code']} 个；行宽 / 日志节选行数告警 {len(stats['warn'])} 条")

        # ---------- 5 截图登记
        out("\n### 5 截图编号登记")
        shots = [f["shot"] + ("（可选）" if f["optional"] else "") for f in all_figs]
        unreg = [f["shot"] for f in all_figs if f["shot"] not in todo]
        out(f"  引用 {len(shots)} 个：{', '.join(shots) or '无'}；未在 SCREENSHOTS_TODO.md 登记：{unreg or '无'}")
        if unreg:
            fails.append(f"{part['file']} 截图未登记 {unreg}")
        miss = [f["shot"] for f in figs if not f["path"]]
        all_missing.extend(miss)
        out(f"  缺图（必选，将生成占位框）：{miss or '无'}")

        # ---------- 6 跨章引用
        out("\n### 6 跨章引用（见 N.x / N.6 第 k 条 / 手写的表 N-k、图 N-k）")
        nref = 0
        bad_refs = []
        in_fence = False
        for i, ln in enumerate(src_lines, 1):
            st = ln.strip()
            if st.startswith("```"):
                in_fence = not in_fence
                continue
            if in_fence or st.startswith("<!--"):
                continue
            s = re.sub(r"\[\[(图|表):[^\]]+\]\]", " ", ln)
            for m in RE_SEE.finditer(s):
                nref += 1
                tgt = m.group(1)
                if tgt not in heads:
                    bad_refs.append((i, f"见 {tgt}", tgt.split(".")[0], "没有这个编号的标题"))
            for m in RE_ERRATA.finditer(s):
                nref += 1
                lab = m.group(1)
                rows = errata_rows.get(lab, 0)
                ks = [int(x) for x in re.findall(r"\d+", m.group(2))]
                over = [k for k in ks if k < 1 or k > rows]
                if over:
                    bad_refs.append((i, m.group(0).strip(), lab, f"{lab}.6 勘误表只有 {rows} 条，引用了第 {over} 条"))
            for m in RE_HAND_NUM.finditer(s):
                nref += 1
                key = f"{m.group(1)} {m.group(2)}-{m.group(3)}"
                if key not in fig_tab_nums:
                    bad_refs.append((i, key, m.group(2), "没有这个图表编号"))
        hard = 0
        for i, what, lab, why in bad_refs:
            strict = (not chapters) or (lab in chapters)
            if strict:
                hard += 1
                out(f"  [FAIL] 第 {i} 行 “{what}”：{why}")
                fails.append(f"{part['file']}:{i} 引用“{what}”无效")
            else:
                out(f"  [warn] 第 {i} 行 “{what}”：{why}（第 {lab} 部分不在本次范围内，可能尚未成文）")
        out(f"  引用 {nref} 处；无效 {len(bad_refs)} 处（硬性 {hard} 处）")

    if not chapters:
        pend = [k for k, v in n7_state.items() if v == "待改写"]
        done = [k for k, v in n7_state.items() if v == "已改写"]
        out(f"\n全书 {MARK} 共 {total_mark} 处；N.7 待改写 {len(pend)} 章 {pend or ''}、已改写 {len(done)} 章 {done or ''}"
            f"（初稿应为 9 处 / 9 章待改写，终稿应为 0 处 / 9 章已改写）")
        out(f"全书内部术语 {INTERNAL_TERMS}：硬性命中 {terms_total[0]} 处；待改写 N.7 素材要点中的提示 {terms_total[1]} 处"
            f"（本人改写时写作“原表”；改写后或 --final 时不再宽限）")
    if a.final:
        final_checks(a, meta, parts, blocks_by, n7_state, n7_text, all_missing, out, fails)
    # 封面信息也查一遍敏感词
    cov = str(meta["cover"])
    for w in PROCESS_WORDS + SENSITIVE:
        if w in cov:
            fails.append(f"meta.json 封面含“{w}”")
    out("\n## 结论：" + ("PASS" if not fails else f"FAIL（{len(fails)} 项）"))
    for f in fails:
        out(f"  - {f}")
    if a.final and fails:
        out("（--final 未通过：若失败项含“疑似未改写”或“N.7 未改写”，请本人改写 report/src/chNN.md 的 N.7 后再查，不要由他人代写）")
    if a.no_log:
        print("\n（--no-log：未写日志）")
    else:
        os.makedirs(os.path.join(ROOT, "logs", "report"), exist_ok=True)
        logp = os.path.join(ROOT, "logs", "report", f"check_{scope}.log")
        with open(logp, "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(lines_out) + "\n")
        print(f"\n日志：{os.path.relpath(logp, ROOT)}")
    sys.exit(1 if fails else 0)


def _norm(s):
    """改写检查的规整：去列表符号、粗体 / 行内代码标记与全部空白。"""
    s = re.sub(r"^\s*(?:[-*]|\d+\.)\s+", "", s)
    s = s.replace("**", "").replace("`", "")
    return re.sub(r"\s+", "", s)


def baseline_points(rev, part):
    """取基准版本中该章 N.7 的要点行（列表行）；返回 (规整后的要点列表, 错误信息)。"""
    rel = f"report/src/{part['file']}"
    r = subprocess.run(["git", "-C", ROOT, "show", f"{rev}:{rel}"], capture_output=True, text=True,
                       encoding="utf-8", errors="replace")
    if r.returncode != 0:
        return None, f"git show {rev}:{rel} 失败：{(r.stderr or '').strip()[:120]}"
    lines = r.stdout.split("\n")
    st, en = section_range(lines, f"## {part['label']}.7 ")
    if not st:
        return None, f"{rev} 版本中找不到 {part['label']}.7"
    pts = [_norm(x) for x in lines[st:en - 1] if re.match(r"^\s*(?:[-*]|\d+\.)\s+\S", x)]
    return [x for x in pts if len(x) >= 8], None


def final_checks(a, meta, parts, blocks_by, n7_state, n7_text, all_missing, out, fails):
    out("\n## 终稿自查（--final）")
    # ① 缺图
    out("\n### ① 缺图清单（可选截图不计）")
    out(f"  必选截图缺图 {len(all_missing)} 张：{all_missing or '无'}")
    if all_missing:
        fails.append(f"终稿仍缺 {len(all_missing)} 张必选截图：{all_missing}")
    # ② 标记与提示行
    out(f"\n### ② {MARK} 与提示行")
    chs = [p for p in parts if p["label"].isdigit()]
    for p in chs:
        L = p["label"]
        body = [x for x in n7_text.get(L, []) if x.strip() and not x.lstrip().startswith(("#", "<!--"))]
        n = cjk_len(" ".join(body))
        ok = n7_state.get(L) == "已改写" and n >= FINAL_N7_MIN_CHARS
        out(f"  第 {L} 章：N.7 状态 {n7_state.get(L)}，正文 {n} 字" + ("" if ok else "  [FAIL]"))
        if n7_state.get(L) != "已改写":
            fails.append(f"第 {L} 章 N.7 未改写（{n7_state.get(L)}）")
        elif n < FINAL_N7_MIN_CHARS:
            fails.append(f"第 {L} 章 N.7 正文只有 {n} 字（< {FINAL_N7_MIN_CHARS}）")
    # ③ 改写检查
    out(f"\n### ③ 改写检查（基准 {a.baseline} 的 N.7 要点行原样保留比例，≥ {REWRITE_RATIO:.0%} 判疑似未改写）")
    for p in chs:
        L = p["label"]
        pts, err = baseline_points(a.baseline, p)
        if err:
            out(f"  [FAIL] 第 {L} 章：{err}")
            fails.append(f"第 {L} 章 改写检查无法执行：{err}")
            continue
        cur = "".join(_norm(x) for x in n7_text.get(L, []))
        kept = [x for x in pts if x in cur]
        ratio = len(kept) / len(pts) if pts else 0.0
        bad = ratio >= REWRITE_RATIO
        out(f"  第 {L} 章：基准要点 {len(pts)} 条，原样保留 {len(kept)} 条（{ratio:.0%}）" + ("  [FAIL] 疑似未改写" if bad else ""))
        for x in kept[:3]:
            out(f"    保留：{x[:60]}")
        if bad:
            fails.append(f"第 {L} 章 N.7 疑似未改写（要点原样保留 {len(kept)}/{len(pts)}）")
    # ④ docx 扫描
    docx = os.path.abspath(a.docx) if a.docx else os.path.join(br.OUT, meta["output_full"])
    out(f"\n### ④ docx 扫描：{os.path.relpath(docx, ROOT) if docx.startswith(ROOT) else os.path.basename(docx)}")
    if not os.path.exists(docx):
        out("  [FAIL] docx 不存在：先运行 python report/build_report.py 构建全书")
        fails.append("docx 不存在")
        return
    newer = []
    srcs = [os.path.join(br.SRC, p["file"]) for p in meta["parts"]] + [os.path.join(HERE, "meta.json")]
    srcs += [b["path"] for p in meta["parts"] for b in blocks_by[p["label"]] if b["t"] == "fig" and b.get("path")]
    dt = os.path.getmtime(docx)
    newer = [os.path.basename(f) for f in srcs if os.path.getmtime(f) > dt]
    out(f"  docx 修改时间 {datetime.datetime.fromtimestamp(dt):%Y-%m-%d %H:%M:%S}；比它新的源文件 / 截图：{newer or '无'}")
    if newer:
        fails.append(f"docx 早于 {len(newer)} 个源文件或截图（{newer[:5]}），请先重建全书再跑 --final")
    z = zipfile.ZipFile(docx)
    names = [n for n in z.namelist()
             if n == "word/document.xml" or re.match(r"word/(header|footer)\d*\.xml$", n)
             or (n.startswith("docProps/") and n.endswith(".xml"))]
    words = PROCESS_WORDS + SENSITIVE + INTERNAL_TERMS + [MARK, HINT, "截图待补"]
    nhit = 0
    for n in names:
        x = z.read(n).decode("utf-8", "ignore")
        t = html.unescape(re.sub(r"<[^>]+>", "", re.sub(r"</w:p>", "\n", x)))
        for w in words:
            k = t.count(w)
            if k:
                nhit += k
                i = t.find(w)
                out(f"  [FAIL] {n} 含“{w}” {k} 处：…{t[max(0, i - 30):i + 30].strip()}…")
                fails.append(f"docx {n} 含“{w}”")
        for m in RE_PHASE.finditer(t):
            nhit += 1
            out(f"  [FAIL] {n} 含阶段编号 {m.group(0)}：…{t[max(0, m.start() - 30):m.end() + 30].strip()}…")
            fails.append(f"docx {n} 含阶段编号 {m.group(0)}")
    out(f"  扫描 {len(names)} 个部件（{', '.join(names)}），命中 {nhit} 处")


def section_range(lines, prefix):
    """返回 (起始行号, 结束行号)：从以 prefix 开头的 h2 到下一个 h1/h2（1 起计）。"""
    # 代码块内以 "# " 开头的行（如 bash 注释）不是标题，先标出围栏内的行
    in_fence, fenced = False, set()
    for i, ln in enumerate(lines, 1):
        if ln.strip().startswith("```"):
            in_fence = not in_fence
            fenced.add(i)
        elif in_fence:
            fenced.add(i)
    start = next((i for i, ln in enumerate(lines, 1) if i not in fenced and ln.startswith(prefix)), None)
    if start is None:
        return (0, 0)
    end = next((i for i, ln in enumerate(lines, 1)
                if i > start and i not in fenced and re.match(r"^#{1,2}\s", ln)), len(lines) + 1)
    return (start, end)


if __name__ == "__main__":
    main()
