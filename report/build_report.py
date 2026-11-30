#!/usr/bin/env python3
"""报告构建：report/src/*.md → report/out/report.html → convert_doc.py → report/out/*.docx

用法（在仓库根 lab/ 下）：
    python report/build_report.py                                  # 全书 → report/out/<meta.output_full>
    python report/build_report.py --chapters 3 --out report/out/样章-第3章.docx
    python report/build_report.py --chapters 3 --html-only         # 只生成 HTML，不转换
环境变量 DOCX_CONVERTER 可指定 convert_doc.py 路径（默认取 workbuddy-docx 插件缓存中版本最新者）。
环境变量 REPORT_SRC / REPORT_SHOTS / REPORT_OUT 可把源文件目录 / 截图根目录 / 输出目录换成临时目录（仅供自测，正常构建不要设置）。
环境变量 DOCX_RPC_TIMEOUT=秒数：转换脚本对本地文档服务的单次请求超时写死为 30 s，宿主内存紧张时全书的
    doc_insert_html_content 会超时；设置后在子进程里于运行时放宽该默认值（不改插件文件，转换与校验流程不变）。
构建输出末尾打印截图缩放表（编号 / 原宽 / 缩放），缩放 < meta.limits.small_shot_scale 的列为"过小截图"；
统计与缩放表写入 report/out/build_stats.json（--html-only 时 docx 字段为 null）。

版面细节（不改 report/src，只作用于生成物）：
  中文引号  生成 HTML 时，段落、列表项、h3、表格单元格、表题、图注、缺图占位框中的直双引号成对换成“”：
            代码框与行内代码不动（行内代码先遮蔽再配对）；一个文本单元内直引号为奇数个时整单元不换；
            一对引号只在"引号内有汉字，或引号外最近的非空白字符是汉字 / 中文标点"时替换，否则保留直引号。
            未替换的位置写入 logs/report/quotes_skipped.log（设了 REPORT_OUT 的自测构建写到 REPORT_OUT 下，不动入库日志）。
  与下段同页 转换器生成 docx 之后，用 zipfile + 正则给 word/document.xml 中 w:body 直属的三类段落加 <w:keepNext/>：
            ① 图片段落（含 <w:drawing>，含封面校徽）及缺图占位段落；② 表题段落（"表 N-k …"且下一个兄弟是 <w:tbl>）；
            ③ 以"："结尾且下一个兄弟是 <w:tbl> 的引导段（如"**SQL**："后接代码框）。
            keepNext 按 w:pPr 子元素顺序插在 w:pStyle 之后（无 pStyle 则在 pPr 开头，无 pPr 则新建）；
            改完复核段落数、表格数、图片数不变且 XML 可解析，否则保留转换器原件并以退出码 1 结束；计数写入 build_stats.json。

源文件语法（Markdown 子集，自写转换器，不依赖第三方库）：
    # 第N章 标题                    章标题（h1），必须与 meta.json 的 title 逐字一致
    ## N.k 标题 / ### N.4.k 标题     节 / 小节（编号写在标题文本里）
    普通段落                        连续非空行合并为一段（首行缩进 2 字）
    - 条目 / 1. 条目                列表；缩进 2 个以上空格的 "- " 为二级条目
    > 文字                          灰色小字提示段
    ```sql [src=logs/…] [lines=a-b]  代码 / 日志块；给 lines= 且块体为空时，按行号从 src 文件原样取行；
    ```                              有 src= 时块下方加小字"来源：…"
    表题：标题 {#标签 w=10,30,60}    紧接其后的管道表格的表题（自动编号"表 N-k"）；w= 为各列宽百分比（可省）
    ![图注](shot:S3-1)              截图（自动编号"图 N-k"），文件 evidence/screenshots/expNN/S3-1.png；
                                     文件不存在时生成带边框的占位段落并列入缺图清单
    ![图注](shot?:S9-2)             可选截图：文件存在时与上一行完全相同；不存在时整张图连同图注都不生成、
                                     不占编号、不列入缺图清单。正文不得用 [[图:…]] 引用可选截图
    行内：**粗体**  `代码`  [[图:S3-1]]  [[表:标签]]（引用自动编号）
    <!-- … -->                      单行注释，忽略
"""
import argparse
import glob
import html
import json
import os
import re
import struct
import subprocess
import sys
import time
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)                     # 仓库根 lab/
SRC = os.environ.get("REPORT_SRC") or os.path.join(HERE, "src")
OUT = os.environ.get("REPORT_OUT") or os.path.join(HERE, "out")
SHOTS = os.environ.get("REPORT_SHOTS") or os.path.join(ROOT, "evidence", "screenshots")
TODO = os.path.join(ROOT, "evidence", "SCREENSHOTS_TODO.md")
# 引号跳过清单：正常构建写入库日志；自测（设了 REPORT_OUT）写到临时输出目录，不覆盖入库日志
QUOTES_LOG = (os.path.join(os.environ["REPORT_OUT"], "quotes_skipped.log") if os.environ.get("REPORT_OUT")
              else os.path.join(ROOT, "logs", "report", "quotes_skipped.log"))


class BuildError(Exception):
    pass


def load_meta():
    with open(os.path.join(HERE, "meta.json"), encoding="utf-8") as f:
        return json.load(f)


def abs_fwd(path):
    """绝对路径，正斜杠（转换引擎对中文绝对路径可用，相对路径与 file:// 会丢图）。"""
    return os.path.abspath(path).replace("\\", "/")


def disp_width(s):
    return sum(2 if unicodedata.east_asian_width(c) in "WF" else 1 for c in s)


def image_size(path):
    with open(path, "rb") as f:
        d = f.read(65536)
    if d[:8] == b"\x89PNG\r\n\x1a\n":
        w, h = struct.unpack(">II", d[16:24])
        return w, h
    if d[:2] == b"\xff\xd8":
        with open(path, "rb") as f:
            d = f.read()
        i = 2
        while i + 9 < len(d):
            if d[i] != 0xFF:
                i += 1
                continue
            m = d[i + 1]
            seg = struct.unpack(">H", d[i + 2:i + 4])[0]
            if m in (0xC0, 0xC1, 0xC2):
                h, w = struct.unpack(">HH", d[i + 5:i + 9])
                return w, h
            i += 2 + seg
    raise BuildError(f"无法识别图片尺寸：{path}")


def load_todo():
    """SCREENSHOTS_TODO.md：编号 → 目的。"""
    reg = {}
    if not os.path.exists(TODO):
        return reg
    with open(TODO, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"^- \[[ xX]\] (S\d+-\d+[a-z]?) \| 目的：([^|]*)\|", line)
            if m:
                reg[m.group(1)] = m.group(2).replace("**", "").strip()   # 占位框是纯文本，去掉清单里的粗体标记
    return reg


# ---------------------------------------------------------------- 解析
RE_FENCE = re.compile(r"^```(\S*)\s*(.*)$")
RE_CAPTION = re.compile(r"^表题：(.+?)\s*(?:\{([^}]*)\})?\s*$")
RE_FIG = re.compile(r"^!\[(.+)\]\(shot(\?)?:(S\d+-\d+[a-z]?)\)\s*$")
RE_LIST = re.compile(r"^(\s*)(?:([-*])|(\d+)\.)\s+(.*)$")
RE_HEADING = re.compile(r"^(#{1,4})\s+(.*)$")


def parse_attrs(s):
    out = {}
    for tok in s.split():
        if tok.startswith("#"):
            out["label"] = tok[1:]
        elif "=" in tok:
            k, v = tok.split("=", 1)
            out[k] = v
    return out


def split_row(line):
    line = line.strip()
    if line.startswith("|"):
        line = line[1:]
    if line.endswith("|") and not line.endswith("\\|"):
        line = line[:-1]
    cells, cur, i = [], "", 0
    while i < len(line):
        if line[i] == "\\" and i + 1 < len(line) and line[i + 1] == "|":
            cur += "|"
            i += 2
            continue
        if line[i] == "|":
            cells.append(cur.strip())
            cur = ""
        else:
            cur += line[i]
        i += 1
    cells.append(cur.strip())
    return cells


def join_lines(lines):
    out = ""
    for ln in lines:
        ln = ln.strip()
        if not out:
            out = ln
        elif re.match(r"[A-Za-z0-9]", out[-1]) and re.match(r"[A-Za-z0-9`*]", ln[0]):
            out += " " + ln
        else:
            out += ln
    return out


def parse_part(path, part):
    """返回 blocks 列表；每个 block 是 dict，带 'line'（源文件行号）。"""
    with open(path, encoding="utf-8") as f:
        raw = f.read()
    if "\u00a0" in raw:
        raise BuildError(f"{path} 含不换行空格 U+00A0（转换时会被删除），请改为普通空格")
    lines = raw.split("\n")
    blocks = []
    i, n = 0, len(lines)
    para = []
    para_line = 0

    def flush_para():
        nonlocal para
        if para:
            blocks.append({"t": "p", "text": join_lines(para), "line": para_line})
            para = []

    while i < n:
        line = lines[i].rstrip("\r")
        s = line.strip()
        ln = i + 1
        if not s or (s.startswith("<!--") and s.endswith("-->")):
            flush_para()
            i += 1
            continue
        m = RE_FENCE.match(s)
        if m:
            flush_para()
            lang, attrs = m.group(1), parse_attrs(m.group(2))
            body = []
            i += 1
            while i < n and lines[i].rstrip("\r").strip() != "```":
                body.append(lines[i].rstrip("\r"))
                i += 1
            if i >= n:
                raise BuildError(f"{path}:{ln} 代码块没有结束的 ```")
            i += 1
            if "lines" in attrs:
                if body:
                    raise BuildError(f"{path}:{ln} 给了 lines= 时块体必须为空（内容按行号从文件取）")
                if "src" not in attrs:
                    raise BuildError(f"{path}:{ln} lines= 需要配合 src=")
                a, b = (int(x) for x in attrs["lines"].split("-"))
                fp = os.path.join(ROOT, attrs["src"])
                with open(fp, encoding="utf-8", errors="replace") as f:
                    flines = f.read().split("\n")
                if b > len(flines) or a < 1 or a > b:
                    raise BuildError(f"{path}:{ln} 行号 {a}-{b} 超出 {attrs['src']} 的范围")
                body = [x.rstrip("\r") for x in flines[a - 1:b]]
            elif "src" in attrs and not os.path.exists(os.path.join(ROOT, attrs["src"])):
                raise BuildError(f"{path}:{ln} 来源文件不存在：{attrs['src']}")
            blocks.append({"t": "code", "lang": lang, "lines": body, "src": attrs.get("src"),
                           "from_file": "lines" in attrs, "line": ln})
            continue
        m = RE_HEADING.match(s)
        if m:
            flush_para()
            blocks.append({"t": "h", "level": len(m.group(1)), "text": m.group(2).strip(), "line": ln})
            i += 1
            continue
        m = RE_CAPTION.match(s)
        if m:
            flush_para()
            attrs = parse_attrs(m.group(2) or "")
            i += 1
            rows = []
            while i < n and lines[i].strip().startswith("|"):
                rows.append(lines[i].rstrip("\r"))
                i += 1
            if len(rows) < 3 or not re.match(r"^\|?\s*:?-{3,}", rows[1].strip()):
                raise BuildError(f"{path}:{ln} 表题后必须紧跟管道表格（表头 + 分隔行 + 至少一行数据）")
            header = split_row(rows[0])
            body = [split_row(r) for r in rows[2:]]
            for k, r in enumerate(body):
                if len(r) != len(header):
                    raise BuildError(f"{path}:{ln + 3 + k} 列数 {len(r)} 与表头 {len(header)} 不符")
            widths = None
            if "w" in attrs:
                widths = [int(x) for x in attrs["w"].split(",")]
                if len(widths) != len(header):
                    raise BuildError(f"{path}:{ln} w= 的列数与表头不符")
            blocks.append({"t": "table", "caption": m.group(1).strip(), "label": attrs.get("label"),
                           "header": header, "rows": body, "widths": widths, "line": ln})
            continue
        if s.startswith("|"):
            raise BuildError(f"{path}:{ln} 表格前缺少“表题：”行")
        m = RE_FIG.match(s)
        if m:
            flush_para()
            blocks.append({"t": "fig", "caption": m.group(1).strip(), "shot": m.group(3),
                           "optional": bool(m.group(2)), "line": ln})
            i += 1
            continue
        if s.startswith(">"):
            flush_para()
            blocks.append({"t": "hint", "text": s.lstrip(">").strip(), "line": ln})
            i += 1
            continue
        m = RE_LIST.match(line)
        if m and not para:
            flush_para()
            ordered = m.group(3) is not None
            items = []        # [ [text, [subtexts]] ]
            base = len(m.group(1))
            while i < n:
                cur = lines[i].rstrip("\r")
                if not cur.strip():
                    break
                mm = RE_LIST.match(cur)
                if mm:
                    ind = len(mm.group(1))
                    if ind > base:
                        if not items:
                            raise BuildError(f"{path}:{i + 1} 二级条目前没有一级条目")
                        items[-1][1].append(mm.group(4).strip())
                    else:
                        items.append([mm.group(4).strip(), []])
                else:
                    # 续行：并入上一条（或上一条的最后一个子条目）
                    if items[-1][1]:
                        items[-1][1][-1] = join_lines([items[-1][1][-1], cur])
                    else:
                        items[-1][0] = join_lines([items[-1][0], cur])
                i += 1
            blocks.append({"t": "list", "ordered": ordered, "items": items, "line": ln})
            continue
        if not para:
            para_line = ln
        para.append(line)
        i += 1
    flush_para()
    return blocks


def number_part(part, blocks, shots_dir, todo):
    """给图、表编号；返回 (labels, figures, tables)。"""
    label = part["label"]
    nfig = ntab = 0
    labels = {}
    seen = set()
    for b in blocks:
        if b["t"] == "fig":
            if b["shot"] in seen:
                raise BuildError(f"{part['file']}:{b['line']} 截图 {b['shot']} 被引用了两次")
            seen.add(b["shot"])
            path = os.path.join(shots_dir, b["shot"] + ".png") if shots_dir else None
            exists = bool(path and os.path.exists(path))
            if b["optional"] and not exists:
                b["skip"] = True          # 可选截图未提供：不编号、不渲染、不计缺图
                continue
            nfig += 1
            b["num"] = f"图 {label}-{nfig}"
            labels["图:" + b["shot"]] = b["num"]
            if exists:
                w, h = image_size(path)
                b["path"] = path
                b["size"] = (w, h)
            else:
                b["path"] = None
                b["purpose"] = todo.get(b["shot"], "")
        elif b["t"] == "table":
            ntab += 1
            b["num"] = f"表 {label}-{ntab}"
            if b["label"]:
                key = "表:" + b["label"]
                if key in labels:
                    raise BuildError(f"{part['file']}:{b['line']} 表标签 {b['label']} 重复")
                labels[key] = b["num"]
    return labels


# ---------------------------------------------------------------- 渲染
RE_REF = re.compile(r"\[\[(图|表):([^\]]+)\]\]")
RE_CODE_SPAN = re.compile(r"`[^`]+`")
RE_CJK_CTX = re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\u3000-\u303f\uff00-\uffef]")   # 汉字 + 中文标点
RE_HAN = re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]")
MASK = "\ue000"           # 私用区字符：遮蔽行内代码（源文件中不会出现）


def cjk_quotes(text, where, stats):
    """直双引号成对换成中文弯引号（左“右”）。规则见文件头"中文引号"；统计与跳过项记入 stats["quotes"]。"""
    if '"' not in text:
        return text
    rec = stats.setdefault("quotes", {"units": 0, "quotes": 0, "pairs": 0, "replaced": 0, "skipped": []})
    spans = []

    def mask(m):
        spans.append(m.group(0))
        return MASK
    masked = RE_CODE_SPAN.sub(mask, text)
    idx = [k for k, c in enumerate(masked) if c == '"']
    if not idx:
        return text                     # 引号都在行内代码里
    rec["units"] += 1
    rec["quotes"] += len(idx)
    if len(idx) % 2:
        rec["skipped"].append({"where": where, "why": f"奇数个直引号（{len(idx)} 个），整单元不换", "text": text[:120]})
        return text
    chars = list(masked)
    for a, b in zip(idx[::2], idx[1::2]):
        rec["pairs"] += 1
        inner = masked[a + 1:b]
        before = masked[:a].rstrip()[-1:]          # 引号外最近的非空白字符
        after = masked[b + 1:].lstrip()[:1]
        if RE_HAN.search(inner) or RE_CJK_CTX.match(before) or RE_CJK_CTX.match(after):
            chars[a], chars[b] = "\u201c", "\u201d"
            rec["replaced"] += 1
            imm_b, imm_a = masked[a - 1:a], masked[b + 1:b + 2]
            if not (RE_HAN.search(inner) or RE_HAN.match(imm_b) or RE_HAN.match(imm_a)):
                # 引号内无汉字、紧邻两侧也不是汉字：靠"中文标点 / 隔一个空格的汉字"判为中文语境，单独列出备查
                k0 = masked[:max(0, a - 15)].count(MASK)
                it = iter(spans[k0:])
                rec.setdefault("relaxed", []).append(
                    {"where": where, "text": re.sub(MASK, lambda _: next(it), masked[max(0, a - 15):b + 16])})
        else:
            ctx = masked[max(0, a - 15):b + 16]
            k0 = masked[:max(0, a - 15)].count(MASK)
            sub = spans[k0:]
            it = iter(sub)
            rec["skipped"].append({"where": where, "why": "引号内无汉字、引号外最近的字符也不是汉字或中文标点（英文语境）",
                                   "text": re.sub(MASK, lambda _: next(it), ctx)})
    out = "".join(chars)
    it = iter(spans)
    return re.sub(MASK, lambda _: next(it), out) if spans else out


def inline(text, refs, where, stats=None):
    if stats is not None:
        text = cjk_quotes(text, where, stats)
    out = []
    parts = re.split(r"(`[^`]+`)", text)
    for seg in parts:
        if seg.startswith("`") and seg.endswith("`") and len(seg) >= 2:
            out.append('<span class="ic">' + html.escape(seg[1:-1], quote=False) + "</span>")
            continue
        e = html.escape(seg, quote=False)

        def ref(m):
            key = f"{m.group(1)}:{m.group(2)}"
            if key not in refs:
                raise BuildError(f"{where} 引用 {m.group(0)} 无法解析")
            return refs[key]
        e = RE_REF.sub(ref, e)
        e = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", e)
        out.append(e)
    return "".join(out)


def render_blocks(part, blocks, refs, sec_idx, meta, stats):
    st = meta["style"]
    maxpx = st["image_max_px"]
    out = []
    h2n = 0
    toc = []          # (level, id, text)
    where = part["file"]
    for b in blocks:
        t = b["t"]
        loc = f"{where}:{b['line']}"
        if t == "h":
            txt = b["text"]
            if b["level"] == 1:
                hid = f"section-{sec_idx}"
                out.append(f'<h1 id="{hid}">{html.escape(txt, quote=False)}</h1>')
                toc.append((1, hid, txt))
            elif b["level"] == 2:
                h2n += 1
                hid = f"section-{sec_idx}-{h2n}"
                out.append(f'<h2 id="{hid}">{html.escape(txt, quote=False)}</h2>')
                toc.append((2, hid, txt))
                stats["h2"] += 1
            elif b["level"] == 3:
                out.append(f"<h3>{inline(txt, refs, loc, stats)}</h3>")
                stats["h3"] += 1
            else:
                raise BuildError(f"{loc} 不支持四级标题")
        elif t == "p":
            out.append(f'<p class="body">{inline(b["text"], refs, loc, stats)}</p>')
        elif t == "hint":
            out.append(f'<p class="hint">{inline(b["text"], refs, loc, stats)}</p>')
        elif t == "list":
            tag = "ol" if b["ordered"] else "ul"
            lis = []
            for text, subs in b["items"]:
                sub = ""
                if subs:
                    sub = "<ul>" + "".join(f"<li>{inline(x, refs, loc, stats)}</li>" for x in subs) + "</ul>"
                lis.append(f"<li>{inline(text, refs, loc, stats)}{sub}</li>")
            out.append(f'<{tag} class="list">' + "".join(lis) + f"</{tag}>")
        elif t == "code":
            stats["code"] += 1
            ps = []
            for x in b["lines"]:
                x = x.replace("\t", "    ").replace("\u00a0", " ")
                if disp_width(x) > meta["limits"]["code_line_width"]:
                    stats["warn"].append(f"{loc} 代码行显示宽度 {disp_width(x)} > {meta['limits']['code_line_width']}（会折行）：{x[:40]}…")
                # 空行：普通空格段落会被引擎删掉，用全角空格 U+3000 占位（实测保留且行高正常）
                ps.append(f'<p class="code">{html.escape(x, quote=False) if x.strip() else chr(0x3000)}</p>')
            if b["from_file"] and len(b["lines"]) > meta["limits"]["log_excerpt_lines"]:
                stats["warn"].append(f"{loc} 日志节选 {len(b['lines'])} 行 > {meta['limits']['log_excerpt_lines']}")
            out.append('<table class="codebox"><tbody><tr><td>' + "".join(ps) + "</td></tr></tbody></table>")
            if b["src"]:
                out.append(f'<p class="src">来源：{html.escape(b["src"], quote=False)}</p>')
        elif t == "table":
            stats["tables"] += 1
            # 表题用表前段落而不用 <caption>：引擎对 <caption> 忽略 CSS 与行内样式，固定为灰色 #888888（实测）
            cap = f'<p class="tabcap">{b["num"]} {inline(b["caption"], refs, loc, stats)}</p>'
            ths = []
            for k, c in enumerate(b["header"]):
                wattr = f' style="width: var(--tw-{b["widths"][k]})"' if b["widths"] else ""
                ths.append(f"<th{wattr}>{inline(c, refs, loc, stats)}</th>")
            trs = "".join("<tr>" + "".join(f"<td>{inline(c, refs, loc, stats)}</td>" for c in r) + "</tr>"
                          for r in b["rows"])
            out.append(cap)
            out.append(f'<table class="data"><thead><tr>{"".join(ths)}</tr></thead><tbody>{trs}</tbody></table>')
        elif t == "fig" and b.get("skip"):
            stats.setdefault("optional_skipped", []).append(b["shot"])
        elif t == "fig":
            stats["figs"] += 1
            if b["optional"]:
                stats.setdefault("optional_shown", []).append(b["shot"])
            cap = f'{b["num"]} {inline(b["caption"], refs, loc, stats)}（截图 {b["shot"]}）'
            if b["path"]:
                w, h = b["size"]
                dw = min(w, maxpx)
                dh = round(h * dw / w)
                out.append(f'<p class="fig"><img src="{html.escape(abs_fwd(b["path"]))}" alt="{b["shot"]}" '
                           f'width="{dw}" height="{dh}"></p>')
                stats["images"] += 1
                stats.setdefault("shots", []).append(
                    {"shot": b["shot"], "fig": b["num"], "width": w, "height": h, "shown": dw,
                     "scale": round(dw / w, 3)})
            else:
                purpose = b.get("purpose") or "（清单中未登记目的）"
                out.append(f'<p class="ph">【截图待补：{b["shot"]} {html.escape(cjk_quotes(purpose, loc, stats), quote=False)}】</p>')
                stats["missing"].append((b["shot"], purpose))
            out.append(f'<p class="caption">{cap}</p>')
        else:
            raise BuildError(f"{loc} 未知块类型 {t}")
    return "\n".join(out), toc


def css(meta, widths):
    st = meta["style"]
    tw = "\n".join(f"  --tw-{w}: {w}%;" for w in sorted(widths))
    return f""":root {{
  --ff-body: "{st['ff_body']}";
  --ff-heading: "{st['ff_heading']}";
  --ff-cover: "{st['ff_cover']}";
  --ff-mono: "{st['ff_mono']}";
  --fs-body: {st['fs_body_pt']}pt;
  --fs-h1: {st['fs_h1_pt']}pt;
  --fs-h2: {st['fs_h2_pt']}pt;
  --fs-h3: {st['fs_h3_pt']}pt;
  --fs-code: {st['fs_code_pt']}pt;
  --fs-caption: {st['fs_caption_pt']}pt;
  --fs-table: {st['fs_table_pt']}pt;
  --fs-hint: {st['fs_hint_pt']}pt;
  --fs-cover-title: {st['fs_cover_title_pt']}pt;
  --fs-cover-info: {st['fs_cover_info_pt']}pt;
  --fs-toc-title: {st['fs_toc_title_pt']}pt;
  --lh-body: {st['lh_body']};
  --lh-code: {st['lh_code']};
  --lh-single: 1.0;
  --fw-bold: 700;
  --fw-normal: 400;
  --color-text: {st['color_text']};
  --color-muted: {st['color_muted']};
  --color-border: {st['color_border']};
  --color-code-bg: {st['color_code_bg']};
  --color-code-border: {st['color_code_border']};
  --color-th-bg: {st['color_th_bg']};
  --page-content-width: {st['content_width_cm']}cm;
  --margin-page-v: {st['page_margin_v_cm']}cm;
  --margin-page-h: {st['page_margin_h_cm']}cm;
  --indent-body: {2 * st['fs_body_pt']}pt;
  --indent-cover-info: {st['fs_cover_info_pt']}pt;
  --indent-none: 0;
  --bw-thin: 1px;
  --w-full: 100%;
  --sp-0: 0pt;
  --sp-xs: 3pt;
  --sp-s: 6pt;
  --sp-m: 12pt;
  --sp-l: 18pt;
  --sp-cover-top: 26pt;
  --sp-cover-logo: 36pt;
  --pad-cell: 2pt;
  --pad-ph: 12pt;
{tw}
}}
@page {{ margin: var(--margin-page-v) var(--margin-page-h); @bottom-center {{ content: counter(page); }} }}
@page cover {{ @bottom-center {{ content: none; }} }}
section[role="cover"] {{ page: cover; }}
body {{ font-family: var(--ff-body); font-size: var(--fs-body); color: var(--color-text);
  max-width: var(--page-content-width); margin-left: auto; margin-right: auto; }}
h1 {{ font-family: var(--ff-heading); font-size: var(--fs-h1); font-weight: var(--fw-bold); color: var(--color-text);
  text-align: {st['h1_align']}; text-indent: var(--indent-none); line-height: var(--lh-body); margin-top: var(--sp-0); margin-bottom: var(--sp-m); }}
h2 {{ font-family: var(--ff-heading); font-size: var(--fs-h2); font-weight: var(--fw-bold); color: var(--color-text);
  text-align: left; text-indent: var(--indent-none); line-height: var(--lh-body); margin-top: var(--sp-m); margin-bottom: var(--sp-s); }}
h3 {{ font-family: var(--ff-heading); font-size: var(--fs-h3); font-weight: var(--fw-bold); color: var(--color-text);
  text-align: left; text-indent: var(--indent-none); line-height: var(--lh-body); margin-top: var(--sp-s); margin-bottom: var(--sp-xs); }}
p.body {{ font-family: var(--ff-body); font-size: var(--fs-body); line-height: var(--lh-body); text-align: justify;
  text-indent: var(--indent-body); margin-top: var(--sp-0); margin-bottom: var(--sp-0); color: var(--color-text); }}
strong {{ font-weight: var(--fw-bold); }}
span.ic {{ font-family: var(--ff-mono); }}
ul.list li, ol.list li {{ font-family: var(--ff-body); font-size: var(--fs-body); line-height: var(--lh-body); text-align: justify;
  text-indent: var(--indent-none); color: var(--color-text); }}
p.hint {{ font-family: var(--ff-body); font-size: var(--fs-hint); color: var(--color-muted); text-align: left;
  text-indent: var(--indent-none); line-height: var(--lh-body); margin-top: var(--sp-0); margin-bottom: var(--sp-xs); }}
table.codebox {{ border-collapse: collapse; width: var(--w-full); }}
table.codebox td {{ background: var(--color-code-bg); border: var(--bw-thin) solid var(--color-code-border); padding: var(--pad-cell); }}
p.code {{ font-family: var(--ff-mono); font-size: var(--fs-code); line-height: var(--lh-code); text-align: left;
  text-indent: var(--indent-none); margin-top: var(--sp-0); margin-bottom: var(--sp-0); color: var(--color-text); }}
p.src {{ font-family: var(--ff-body); font-size: var(--fs-caption); color: var(--color-muted); text-align: left;
  text-indent: var(--indent-none); line-height: var(--lh-single); margin-top: var(--sp-xs); margin-bottom: var(--sp-s); }}
table.data {{ border-collapse: collapse; width: var(--w-full); }}
p.tabcap {{ font-family: var(--ff-body); font-size: var(--fs-caption); font-weight: var(--fw-bold); text-align: center;
  text-indent: var(--indent-none); line-height: var(--lh-single); margin-top: var(--sp-s); margin-bottom: var(--sp-xs); color: var(--color-text); }}
table.data th {{ font-family: var(--ff-body); font-size: var(--fs-table); font-weight: var(--fw-bold); text-align: center;
  text-indent: var(--indent-none); line-height: var(--lh-single); background: var(--color-th-bg); border: var(--bw-thin) solid var(--color-border); padding: var(--pad-cell); }}
table.data td {{ font-family: var(--ff-body); font-size: var(--fs-table); text-align: left; text-indent: var(--indent-none);
  line-height: var(--lh-single); border: var(--bw-thin) solid var(--color-border); padding: var(--pad-cell); }}
p.fig {{ font-size: var(--fs-body); text-align: center; text-indent: var(--indent-none); margin-top: var(--sp-s); margin-bottom: var(--sp-0); line-height: var(--lh-single); }}
p.caption {{ font-family: var(--ff-body); font-size: var(--fs-caption); text-align: center; text-indent: var(--indent-none);
  line-height: var(--lh-single); margin-top: var(--sp-xs); margin-bottom: var(--sp-s); color: var(--color-text); }}
p.ph {{ font-family: var(--ff-body); font-size: var(--fs-body); text-align: center; text-indent: var(--indent-none);
  line-height: var(--lh-body); border: var(--bw-thin) dashed var(--color-border); padding: var(--pad-ph); margin-top: var(--sp-s); color: var(--color-muted); }}
p.cover-title {{ font-family: var(--ff-cover); font-size: var(--fs-cover-title); font-weight: var(--fw-normal); text-align: center;
  text-indent: var(--indent-none); line-height: var(--lh-body); margin-top: var(--sp-0); margin-bottom: var(--sp-0); }}
p.cover-first {{ margin-top: var(--sp-cover-top); }}
p.cover-logo {{ font-size: var(--fs-body); text-align: center; text-indent: var(--indent-none); line-height: var(--lh-single); margin-top: var(--sp-cover-logo); margin-bottom: var(--sp-cover-logo); }}
p.cover-info {{ font-family: var(--ff-cover); font-size: var(--fs-cover-info); text-align: left; text-indent: var(--indent-cover-info);
  line-height: var(--lh-body); margin-top: var(--sp-0); margin-bottom: var(--sp-0); }}
p.toc-title {{ font-family: var(--ff-heading); font-size: var(--fs-toc-title); font-weight: var(--fw-bold); text-align: center;
  text-indent: var(--indent-none); line-height: var(--lh-body); margin-bottom: var(--sp-m); }}
.toc-list, .toc-list ol, .toc-list ul {{ list-style: none; }}
.toc-list li {{ font-family: var(--ff-body); font-size: var(--fs-body); text-align: left; text-indent: var(--indent-none); line-height: var(--lh-body); }}
"""


def render_html(meta, selected, rendered, stats, widths):
    cov = meta["cover"]
    logo = os.path.join(HERE, cov["logo"])
    if not os.path.exists(logo):
        raise BuildError(f"缺少校徽 {logo}")
    lp = cov["logo_px"]
    cover = ['<section role="cover">']
    for k, tl in enumerate(cov["title_lines"]):
        cls = "cover-title cover-first" if k == 0 else "cover-title"
        cover.append(f'<p class="{cls}">{html.escape(tl, quote=False)}</p>')
    cover.append(f'<p class="cover-logo"><img src="{html.escape(abs_fwd(logo))}" alt="校徽" width="{lp}" height="{lp}"></p>')
    for k, v in cov["info"]:
        cover.append(f'<p class="cover-info">{html.escape(k, quote=False)}：{html.escape(v, quote=False)}</p>')
    cover.append("</section>")

    toc = ['<section role="cover">', '<nav class="doc-toc" aria-label="文档目录">', '<p class="toc-title">目录</p>',
           '<ol class="toc-list">']
    for body, entries in rendered:
        top = [e for e in entries if e[0] == 1]
        subs = [e for e in entries if e[0] == 2]
        if len(top) != 1:
            raise BuildError("每个部分必须恰有一个 h1")
        li = f'<li><a href="#{top[0][1]}">{html.escape(top[0][2], quote=False)}</a>'
        if subs:
            li += "<ol>" + "".join(f'<li><a href="#{i}">{html.escape(t, quote=False)}</a></li>' for _, i, t in subs) + "</ol>"
        toc.append(li + "</li>")
        stats["toc_entries"] += 1 + len(subs)
    toc += ["</ol>", "</nav>", "</section>"]

    bodies = []
    for k, (body, _) in enumerate(rendered):
        restart = ' data-page-restart="1"' if k == 0 else ""
        bodies.append(f'<section role="body"{restart}>\n{body}\n</section>')

    return ("<!DOCTYPE html>\n"
            '<html lang="zh-CN"><head><meta charset="utf-8">'
            '<meta name="docx-page-size" content="A4">'
            f"<title>{html.escape(meta['doc_title'], quote=False)}</title>\n"
            f"<style>\n{css(meta, widths)}</style></head>\n<body>\n"
            + "\n".join(cover) + "\n" + "\n".join(toc) + "\n" + "\n".join(bodies) + "\n</body></html>\n")


# ---------------------------------------------------------------- 模型（供 check_report.py 复用）
def build_model(meta, chapters=None):
    """解析全部部分并编号（引用可跨章）；返回 (parts, blocks_by_label, refs, todo)。"""
    todo = load_todo()
    refs = {}
    blocks_by = {}
    optional = set()          # (编号, 文件)
    for part in meta["parts"]:
        fp = os.path.join(SRC, part["file"])
        if not os.path.exists(fp):
            raise BuildError(f"缺少源文件 report/src/{part['file']}")
        blocks = parse_part(fp, part)
        hs = [b for b in blocks if b["t"] == "h" and b["level"] == 1]
        if len(hs) != 1 or hs[0]["text"] != part["title"]:
            got = hs[0]["text"] if hs else "（无）"
            raise BuildError(f"{part['file']} 的章标题应为“{part['title']}”，实际“{got}”")
        shots_dir = os.path.join(SHOTS, part["exp"]) if part.get("exp") else None
        refs.update(number_part(part, blocks, shots_dir, todo))
        blocks_by[part["label"]] = blocks
        optional.update((b["shot"], part["file"]) for b in blocks if b["t"] == "fig" and b["optional"])
    # 可选截图可能不出现，正文引用它会让编号悬空：不论文件是否存在，一律视为错误
    for part in meta["parts"]:
        text = open(os.path.join(SRC, part["file"]), encoding="utf-8").read()
        for m in RE_REF.finditer(text):
            if m.group(1) == "图" and m.group(2) in dict(optional):
                raise BuildError(f"{part['file']} 引用了可选截图 {m.group(0)}（可选截图不得被正文按编号引用）")
    if chapters:
        labels = [p["label"] for p in meta["parts"]]
        for c in chapters:
            if c not in labels:
                raise BuildError(f"--chapters 中的 {c} 不在 meta.json 的 parts 里（可选：{','.join(labels)}）")
        parts = [p for p in meta["parts"] if p["label"] in chapters]
    else:
        parts = list(meta["parts"])
    return parts, blocks_by, refs, todo


def find_converter():
    env = os.environ.get("DOCX_CONVERTER")
    if env:
        if not os.path.exists(env):
            raise BuildError(f"DOCX_CONVERTER 指向的文件不存在：{env}")
        return env
    home = os.environ.get("USERPROFILE") or os.path.expanduser("~")
    pat = os.path.join(home, ".workbuddy", "plugins", "cache", "workbuddy-builtin", "workbuddy-docx", "*",
                       "skills", "html-to-doc", "scripts", "convert_doc.py")
    cands = glob.glob(pat)
    if not cands:
        raise BuildError(f"找不到 convert_doc.py（{pat}）；可设环境变量 DOCX_CONVERTER")

    def ver(p):
        d = os.path.basename(os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(p)))))
        m = re.match(r"(\d+)\.(\d+)\.(\d+)", d)
        return tuple(int(x) for x in m.groups()) if m else (0, 0, 0)
    return max(cands, key=ver)


def recheck_c1(conv, html_path, docx_path, verify):
    """convert_doc.py 的出门校验 C-1 会误报：HTML 侧段落特征做了实体反转义（含 < > &），
    docx 侧却直接拿 document.xml 的原始文本（&lt; &gt; &amp;）比对。这里只在"校验唯一的问题是 C-1"时，
    用同一个特征提取函数、对 docx 文本先去标签再反转义，重新逐段比对；真正缺失 0 段才放行。"""
    import zipfile
    info = {"accepted": False, "reported": None, "feats": 0, "still_missing": []}
    if not isinstance(verify, dict):
        return info
    issues = verify.get("issues") or []
    info["reported"] = (verify.get("content") or {}).get("missing_count")
    if not issues or any(not str(i).startswith("[C-1]") for i in issues):
        info["other_issues"] = [i for i in issues if not str(i).startswith("[C-1]")]
        return info
    sys.path.insert(0, os.path.dirname(conv))
    try:
        import verify_output as vo
    finally:
        sys.path.pop(0)
    with open(html_path, encoding="utf-8") as f:
        feats = vo.html_paragraph_feats(f.read())
    doc = zipfile.ZipFile(docx_path).read("word/document.xml").decode("utf-8", "ignore")
    plain = re.sub(r"\s+", "", html.unescape(re.sub(r"<[^>]+>", "", doc)))
    missing = [x for x in feats if x not in plain]
    info.update(feats=len(feats), still_missing=missing[:20], accepted=not missing)
    return info


# ---------------------------------------------------------------- docx 后处理：与下段同页（keepNext）
RE_BODY_CHILD = re.compile(r"<(/?)w:(p|tbl|sectPr)(?=[\s>/])[^>]*?(/?)>")
RE_WT = re.compile(r"<w:t(?:\s[^>]*)?>([^<]*)</w:t>")
RE_TABCAP = re.compile(r"表 [1-9AB]-\d+ ")
RE_P_HEAD = re.compile(r"<w:p(?:\s[^>]*)?>")
RE_PPR = re.compile(r"<w:pPr(?:\s[^>]*)?(/?)>")
RE_PSTYLE = re.compile(r"<w:pStyle\b[^>]*?(?:/>|>.*?</w:pStyle>)", re.S)


def _body_children(body):
    """w:body 的直属子元素：[(名称, 起, 止)]。按同名标签计深度配对（表格里的段落、段落里的 w:pPr 不会被当成直属元素）。"""
    items, i, n = [], 0, len(body)
    while i < n:
        m = RE_BODY_CHILD.search(body, i)
        if not m:
            break
        if m.group(1):
            raise BuildError(f"document.xml 结构异常：w:body 下出现多余的结束标签 {m.group(0)}")
        name = m.group(2)
        if m.group(3) == "/":
            items.append((name, m.start(), m.end()))
            i = m.end()
            continue
        pat = re.compile(r"<(/?)w:%s(?=[\s>/])[^>]*?(/?)>" % name)
        depth, j = 1, m.end()
        while depth:
            mm = pat.search(body, j)
            if not mm:
                raise BuildError(f"document.xml 结构异常：<w:{name}> 没有闭合")
            if mm.group(1):
                depth -= 1
            elif mm.group(2) != "/":
                depth += 1
            j = mm.end()
        items.append((name, m.start(), j))
        i = j
    return items


def _add_keep_next(p):
    """给一个 <w:p>…</w:p> 加 <w:keepNext/>（按 CT_PPr 子元素顺序：pStyle 之后、其余之前）；返回 (新段落, 是否改动)。"""
    head = RE_P_HEAD.match(p)
    if not head:
        return p, False                  # <w:p/> 空段落
    k = head.end()
    m = RE_PPR.match(p, k)
    if not m:
        return p[:k] + "<w:pPr><w:keepNext/></w:pPr>" + p[k:], True
    if m.group(1) == "/":
        return p[:m.start()] + "<w:pPr><w:keepNext/></w:pPr>" + p[m.end():], True
    end = p.find("</w:pPr>", m.end())
    if "<w:keepNext" in p[m.end():end]:
        return p, False
    pos = m.end()
    ms = RE_PSTYLE.match(p, pos)
    if ms:
        pos = ms.end()
    return p[:pos] + "<w:keepNext/>" + p[pos:], True


def keep_with_next(docx_path):
    """转换器生成 docx 之后给三类段落加 keepNext（见文件头"与下段同页"）。失败时不改原文件并抛 BuildError。"""
    import zipfile
    import xml.etree.ElementTree as ET
    with zipfile.ZipFile(docx_path) as z:
        infos = z.infolist()
        data = {i.filename: z.read(i.filename) for i in infos}
    xml = data["word/document.xml"].decode("utf-8")
    b0 = xml.find("<w:body>")
    b1 = xml.rfind("</w:body>")
    if b0 < 0 or b1 < 0:
        raise BuildError("document.xml 中找不到 <w:body>")
    b0 += len("<w:body>")
    body = xml[b0:b1]
    items = _body_children(body)
    cnt = {"drawing": 0, "placeholder": 0, "tabcap": 0, "colon_tbl": 0}
    target = dict(cnt)
    already = 0
    pieces, last = [], 0
    for k, (name, s, e) in enumerate(items):
        if name != "p":
            continue
        seg = body[s:e]
        txt = "".join(RE_WT.findall(seg))
        nxt = items[k + 1][0] if k + 1 < len(items) else None
        kind = None
        if "<w:drawing" in seg:
            kind = "drawing"
        elif txt.startswith("【截图待补"):
            kind = "placeholder"
        elif RE_TABCAP.match(txt) and nxt == "tbl":
            kind = "tabcap"
        elif txt.rstrip().endswith("：") and nxt == "tbl":
            kind = "colon_tbl"
        if not kind:
            continue
        target[kind] += 1
        new, changed = _add_keep_next(seg)
        if changed:
            cnt[kind] += 1
            pieces.append(body[last:s])
            pieces.append(new)
            last = e
        else:
            already += 1
    pieces.append(body[last:])
    new_body = "".join(pieces)
    # 表头行（w:tblHeader）里的段落也加 keepNext：否则表头可能单独留在页底、数据从下一页开始（12-01 复检在 4 页发现）
    hdr_rows = hdr_paras = 0

    def _fix_header_row(mrow):
        nonlocal hdr_rows, hdr_paras
        row = mrow.group(0)
        if "<w:tblHeader" not in row:
            return row
        hdr_rows += 1
        out, pos = [], 0
        for mp in re.finditer(r"<w:p(?=[\s>])[^>]*>.*?</w:p>", row, re.S):
            new, changed = _add_keep_next(mp.group(0))
            out.append(row[pos:mp.start()]); out.append(new); pos = mp.end()
            hdr_paras += changed
        out.append(row[pos:])
        return "".join(out)
    new_body = re.sub(r"<w:tr(?=[\s>])[^>]*>.*?</w:tr>", _fix_header_row, new_body, flags=re.S)
    cnt["tbl_header"] = hdr_paras
    target["tbl_header"] = hdr_rows
    new_xml = xml[:b0] + new_body + xml[b1:]

    def counts(x):
        return {"paragraphs": len(re.findall(r"<w:p[\s>/]", x)), "tables": len(re.findall(r"<w:tbl[\s>]", x)),
                "drawings": len(re.findall(r"<w:drawing[\s>]", x)), "keepNext": x.count("<w:keepNext")}
    before, after = counts(xml), counts(new_xml)
    added = sum(cnt.values())
    problems = [f"{k} {before[k]} → {after[k]}" for k in ("paragraphs", "tables", "drawings") if before[k] != after[k]]
    if after["keepNext"] - before["keepNext"] != added:
        problems.append(f"keepNext 增量 {after['keepNext'] - before['keepNext']} ≠ 插入数 {added}")
    # 复核：目标段落现在都带 keepNext
    items2 = _body_children(new_body)
    missing = 0
    for k, (name, s, e) in enumerate(items2):
        if name != "p":
            continue
        seg = new_body[s:e]
        txt = "".join(RE_WT.findall(seg))
        nxt = items2[k + 1][0] if k + 1 < len(items2) else None
        hit = ("<w:drawing" in seg or txt.startswith("【截图待补") or (RE_TABCAP.match(txt) and nxt == "tbl")
               or (txt.rstrip().endswith("：") and nxt == "tbl"))
        if hit and "<w:keepNext" not in seg:
            missing += 1
    if missing:
        problems.append(f"复核时仍有 {missing} 个目标段落没有 keepNext")
    if len(items2) != len(items):
        problems.append(f"w:body 直属元素数 {len(items)} → {len(items2)}")
    try:
        ET.fromstring(new_xml.encode("utf-8"))
    except ET.ParseError as e:
        problems.append(f"改后的 document.xml 无法解析：{e}")
    if problems:
        raise BuildError("keepNext 后处理复核失败（docx 保持转换器原样）：" + "；".join(problems))
    data["word/document.xml"] = new_xml.encode("utf-8")
    tmp = docx_path + ".keepnext.tmp"
    with zipfile.ZipFile(tmp, "w") as zo:
        for i in infos:                  # 保持原有顺序、压缩方式与时间戳；其余部件逐字节不变
            zi = zipfile.ZipInfo(i.filename, date_time=i.date_time)
            zi.compress_type, zi.external_attr, zi.create_system = i.compress_type, i.external_attr, i.create_system
            zo.writestr(zi, data[i.filename])
    with zipfile.ZipFile(tmp) as zt:
        bad = zt.testzip()
        same = all(zt.read(i.filename) == data[i.filename] for i in infos)
    if bad or not same:
        os.remove(tmp)
        raise BuildError(f"keepNext 后处理写出的 zip 校验失败（{bad or '内容不一致'}），docx 保持转换器原样")
    os.replace(tmp, docx_path)
    return {"added": cnt, "targets": target, "already_present": already, "before": before, "after": after,
            "body_children": {"p": sum(1 for x in items if x[0] == "p"), "tbl": sum(1 for x in items if x[0] == "tbl")}}


def _write_quotes_log(stats, parts):
    q = stats.get("quotes") or {"units": 0, "quotes": 0, "pairs": 0, "replaced": 0, "skipped": []}
    lines = [f"# 中文引号替换：未替换清单 | {time.strftime('%Y-%m-%d %H:%M:%S')} | 部分：{','.join(p['label'] for p in parts)}",
             "# 规则：段落、列表项、h3、表格单元格、表题、图注、缺图占位框中的直双引号成对换成“”；代码框与行内代码不动；",
             "#       一个文本单元内直引号为奇数个时整单元不换；一对引号只在引号内有汉字、或引号外最近的非空白字符是汉字 / 中文标点时替换。",
             f"# 含直引号的文本单元 {q['units']} 个，直引号 {q['quotes']} 个、{q['pairs']} 对；替换 {q['replaced']} 对；"
             f"未替换 {len(q['skipped'])} 处（奇数个 {sum(1 for x in q['skipped'] if x['why'].startswith('奇数'))} 个单元、"
             f"英文语境 {sum(1 for x in q['skipped'] if not x['why'].startswith('奇数'))} 对）", ""]
    lines.append("## 未替换（保留直引号）")
    for x in q["skipped"]:
        lines.append(f"{x['where']}\t{x['why']}\t{x['text']}")
    if not q["skipped"]:
        lines.append("（无）")
    rel = q.get("relaxed", [])
    lines += ["", f"## 已替换、但只因引号外是中文标点或隔一个空格的汉字才判为中文语境的对（{len(rel)} 对，备查）"]
    lines += [f"{x['where']}\t{x['text']}" for x in rel] or ["（无）"]
    os.makedirs(os.path.dirname(QUOTES_LOG), exist_ok=True)
    with open(QUOTES_LOG, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    return q


def main():
    ap = argparse.ArgumentParser(description="报告构建：src/*.md → HTML → docx")
    ap.add_argument("--chapters", help="只构建指定部分，逗号分隔（如 3 或 1,3 或 A）；默认全书")
    ap.add_argument("--out", help="输出 docx 路径（默认 report/out/<meta.output_full>）")
    ap.add_argument("--html-only", action="store_true", help="只生成 report/out/report.html，不转换")
    a = ap.parse_args()

    meta = load_meta()
    chapters = [c.strip() for c in a.chapters.split(",")] if a.chapters else None
    stats = {"h2": 0, "h3": 0, "code": 0, "tables": 0, "figs": 0, "images": 0, "toc_entries": 0,
             "missing": [], "warn": []}
    try:
        parts, blocks_by, refs, _ = build_model(meta, chapters)
        rendered = []
        widths = set()
        for k, part in enumerate(parts, 1):
            blocks = blocks_by[part["label"]]
            for b in blocks:
                if b["t"] == "table" and b["widths"]:
                    widths.update(b["widths"])
            rendered.append(render_blocks(part, blocks, refs, k, meta, stats))
        doc = render_html(meta, parts, rendered, stats, widths)
    except BuildError as e:
        print(f"[build] 失败：{e}", file=sys.stderr)
        sys.exit(2)

    os.makedirs(OUT, exist_ok=True)
    html_path = os.path.join(OUT, "report.html")
    with open(html_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(doc)
    out = os.path.abspath(a.out) if a.out else os.path.join(OUT, meta["output_full"])

    print(f"部分：{len(parts)}（{', '.join(p['label'] for p in parts)}）  h2：{stats['h2']}  h3：{stats['h3']}")
    print(f"图：{stats['figs']}（嵌入图片 {stats['images']}，缺图 {len(stats['missing'])}）  表：{stats['tables']}  代码块：{stats['code']}  目录条目：{stats['toc_entries']}")
    osh, osk = stats.get("optional_shown", []), stats.get("optional_skipped", [])
    if osh or osk:
        print(f"可选截图：已嵌入 {len(osh)} 张{('（' + '、'.join(osh) + '）') if osh else ''}；"
              f"未提供、不生成 {len(osk)} 张{('（' + '、'.join(osk) + '）') if osk else ''}")
    print(f"HTML：{os.path.relpath(html_path, ROOT)}  {os.path.getsize(html_path)} 字节")
    q = _write_quotes_log(stats, parts)
    print(f"中文引号：含直引号的文本单元 {q['units']} 个、直引号 {q['quotes']} 个（{q['pairs']} 对），替换 {q['replaced']} 对，"
          f"未替换 {len(q['skipped'])} 处 → {os.path.relpath(QUOTES_LOG, ROOT) if QUOTES_LOG.startswith(ROOT) else QUOTES_LOG}")
    qstat = {k: q[k] for k in ("units", "quotes", "pairs", "replaced")}
    qstat["skipped"] = len(q["skipped"])
    for w in stats["warn"]:
        print(f"[warn] {w}")
    small = _print_shots(meta, stats)
    if a.html_only:
        _write_stats(parts, stats, html_path, small, {"docx": None, "docx_bytes": None, "convert_seconds": None,
                                                      "quotes": qstat, "keep_next": None})
        _print_missing(stats)
        return

    conv = find_converter()
    print(f"转换脚本：{conv}")
    args = ["--html", html_path, "--output", out, "--require-page-furniture", "--require-toc"]
    cmd = [sys.executable, conv] + args
    rpc_timeout = os.environ.get("DOCX_RPC_TIMEOUT", "").strip()
    if rpc_timeout:
        if not rpc_timeout.isdigit() or int(rpc_timeout) < 30:
            print(f"[build] DOCX_RPC_TIMEOUT 应为 ≥ 30 的整数秒，实际 {rpc_timeout!r}", file=sys.stderr)
            sys.exit(2)
        shim = ("import sys, runpy; sys.path.insert(0, {d!r}); import edsdk; "
                "edsdk._request.__defaults__ = (None, {t}); "
                "sys.argv = [{c!r}] + sys.argv[1:]; runpy.run_path({c!r}, run_name='__main__')"
                ).format(d=os.path.dirname(conv), c=conv, t=int(rpc_timeout))
        cmd = [sys.executable, "-c", shim] + args
        print(f"文档服务单次请求超时放宽为 {rpc_timeout} s（DOCX_RPC_TIMEOUT）")
    t0 = time.time()
    r = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    dt = time.time() - t0
    last = [x for x in (r.stdout or "").strip().splitlines() if x.strip()]
    res = None
    if last:
        try:
            res = json.loads(last[-1])
        except json.JSONDecodeError:
            res = None
    c1_recheck = None
    if (r.returncode != 0 and res and not res.get("success") and str(res.get("error", "")).startswith("[verify]")
            and os.path.exists(out)):
        c1_recheck = recheck_c1(conv, html_path, out, res.get("verify"))
        if c1_recheck["accepted"]:
            res["success"] = True
    if not res or not res.get("success"):
        print(f"[convert] 失败（退出码 {r.returncode}，{dt:.1f} s）", file=sys.stderr)
        if c1_recheck:
            print(f"  C-1 复核：{json.dumps(c1_recheck, ensure_ascii=False)[:1500]}", file=sys.stderr)
        if res:
            print(f"  error: {res.get('error')}", file=sys.stderr)
            for k in ("preflight", "verify"):
                if res.get(k):
                    print(f"  {k}: {json.dumps(res[k], ensure_ascii=False)[:1500]}", file=sys.stderr)
        else:
            print((r.stdout or "")[-1500:], file=sys.stderr)
        print((r.stderr or "")[-1500:], file=sys.stderr)
        sys.exit(1)
    try:
        kn = keep_with_next(out)
    except BuildError as e:
        print(f"[keepNext] 失败：{e}", file=sys.stderr)
        sys.exit(1)
    t_ = kn["targets"]
    print(f"keepNext 后处理：图片段落 {kn['added']['drawing']}/{t_['drawing']}、缺图占位 {kn['added']['placeholder']}/{t_['placeholder']}、"
          f"表题 {kn['added']['tabcap']}/{t_['tabcap']}、以“：”结尾的引导段 {kn['added']['colon_tbl']}/{t_['colon_tbl']}、"
          f"表头行段落 {kn['added']['tbl_header']}（{t_['tbl_header']} 个表头行）"
          f"（新增/目标；原已有 {kn['already_present']}）；段落 {kn['before']['paragraphs']}、表格 {kn['before']['tables']}、"
          f"图片 {kn['before']['drawings']} 改前改后一致；keepNext 总数 {kn['before']['keepNext']} → {kn['after']['keepNext']}")
    size = os.path.getsize(out)
    print(f"DOCX：{out}  {size} 字节（{size / 1048576:.2f} MiB）  转换耗时 {dt:.1f} s  chunks={res.get('chunks')}")
    v = res.get("verify") or {}
    if c1_recheck:
        print(f"[verify] 转换脚本的出门校验只报了 C-1（{c1_recheck['reported']} 段）；用 XML 反转义后的 docx 文本复核 "
              f"{c1_recheck['feats']} 个段落特征，真正缺失 0 段 → 判为误报（该校验未对 docx 文本做 &lt;/&gt;/&amp; 反转义）")
    elif isinstance(v, dict) and v.get("issues"):
        print(f"[verify] issues: {v['issues']}")
    _write_stats(parts, stats, html_path, small,
                 {"docx": out, "docx_bytes": size, "convert_seconds": round(dt, 1), "converter": conv,
                  "aigc_tag": res.get("aigc_tag"), "verify": res.get("verify"), "c1_recheck": c1_recheck,
                  "quotes": qstat, "keep_next": kn})
    _print_missing(stats)


def _write_stats(parts, stats, html_path, small, extra):
    """report/out/build_stats.json：构建统计 + 截图缩放表（--html-only 时 docx 相关字段为 null）。"""
    with open(os.path.join(OUT, "build_stats.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump({"parts": [p["label"] for p in parts], "html_bytes": os.path.getsize(html_path),
                   **{k: stats[k] for k in ("h2", "h3", "code", "tables", "figs", "images", "toc_entries")},
                   "missing": stats["missing"],
                   "optional_shown": stats.get("optional_shown", []),
                   "optional_skipped": stats.get("optional_skipped", []), **extra,
                   "shots": stats.get("shots", []), "small_shots": small},
                  f, ensure_ascii=False, indent=1)


def _print_shots(meta, stats):
    """截图缩放表：编号 / 原宽 px / 缩放比例；缩放 < 阈值的列为过小截图（按缩放升序）。返回过小截图列表。"""
    shots = stats.get("shots", [])
    thr = meta["limits"].get("small_shot_scale", 0.40)
    if not shots:
        print("截图缩放表：无嵌入截图")
        return []
    print(f"截图缩放表（{len(shots)} 张；显示宽 = min(原宽, {meta['style']['image_max_px']} px)）：")
    print("  编号        图号      原宽 px  缩放")
    for s in shots:
        flag = "  过小" if s["scale"] < thr else ""
        print(f"  {s['shot']:<10}  {s['fig']:<8}  {s['width']:>7}  {s['scale'] * 100:5.1f}%{flag}")
    scales = sorted(s["scale"] for s in shots)
    mid = scales[len(scales) // 2] if len(scales) % 2 else (scales[len(scales) // 2 - 1] + scales[len(scales) // 2]) / 2
    small = sorted((s for s in shots if s["scale"] < thr), key=lambda s: s["scale"])
    print(f"  缩放中位数 {mid * 100:.1f}%；缩放 < {thr * 100:.0f}% 的过小截图 {len(small)} 张"
          + ("：" + "、".join(f"{s['shot']}（{s['scale'] * 100:.1f}%）" for s in small) if small else ""))
    return small


def _print_missing(stats):
    if stats["missing"]:
        print(f"缺图清单（{len(stats['missing'])}）：")
        for sid, p in stats["missing"]:
            print(f"  {sid}  {p}")
    else:
        print("缺图清单：无")


if __name__ == "__main__":
    main()
