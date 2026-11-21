#!/usr/bin/env python3
"""Word 排版检查的人读小结：python report/word_qa.py [--json report/out/word_qa.json] [--no-log]

读 report/word_export.ps1 写出的 JSON（Word 真实分页后的事实）与 report/out/build_stats.json，输出到
logs/report/word_qa.log（--no-log 只打印）：
  1 总页数、各章（一级标题）起始页（物理页 / 页脚页码）与页数
  2 跨页清单（硬性，应为 0；单个对象高于一页的除外并单列）：
      图片与其后图注不在同一页；缺图占位框与图注不在同一页；表题与表格首行不在同一页；
      二、三级标题落在页面最后一行（标题结束页 ≠ 下一段开始页）
  3 参考项（不判失败）：以“：”结尾的引导段与其后代码框 / 表格分页；首行本身跨页的表格（长代码框）
  4 PDF 图片清晰度：解析 PDF 中 /Subtype /Image 的 /Width，与各截图原始像素宽对照，列出被下采样超过 30% 的截图
    （Word 图片段落的顺序 = build_stats.json 中 shots 的顺序；同页多图时按宽高比配对）
有硬性跨页项时退出码 1（JSON 缺失或 Word 导出失败时退出码 2）。
"""
import argparse
import datetime
import json
import os
import re
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.environ.get("REPORT_OUT") or os.path.join(HERE, "out")
RE_FIGCAP = re.compile(r"^图 [1-9AB]-\d+ ")
RE_TABCAP = re.compile(r"^表 [1-9AB]-\d+ ")
DOWNSAMPLE_LIMIT = 0.30


# ---------------------------------------------------------------- PDF（只用标准库：正则 + zlib）
RE_OBJ = re.compile(rb"(?<![0-9])(\d+)\s+(\d+)\s+obj\b")


def pdf_objects(data):
    """{对象号: 字典文本(bytes)}；含对象流（/Type /ObjStm）中的对象。只取到 stream / endobj 之前的字典部分。"""
    objs = {}
    streams = {}
    for m in RE_OBJ.finditer(data):
        num = int(m.group(1))
        s = m.end()
        e_obj = data.find(b"endobj", s)
        e_str = data.find(b"stream", s)
        if e_str != -1 and (e_obj == -1 or e_str < e_obj):
            objs[num] = data[s:e_str]
            st = e_str + len(b"stream")
            if data[st:st + 2] == b"\r\n":
                st += 2
            elif data[st:st + 1] in (b"\n", b"\r"):
                st += 1
            streams[num] = st
        else:
            objs[num] = data[s:e_obj if e_obj != -1 else s + 4096]
    for num, d in list(objs.items()):
        if re.search(rb"/Type\s*/ObjStm", d):
            n = int(re.search(rb"/N\s+(\d+)", d).group(1))
            first = int(re.search(rb"/First\s+(\d+)", d).group(1))
            length = re.search(rb"/Length\s+(\d+)(?!\s+\d+\s+R)", d)
            if not length:
                continue
            raw = data[streams[num]:streams[num] + int(length.group(1))]
            try:
                body = zlib.decompress(raw)
            except zlib.error:
                continue
            head = body[:first].split()
            pairs = [(int(head[2 * k]), int(head[2 * k + 1])) for k in range(n)]
            for k, (onum, off) in enumerate(pairs):
                end = pairs[k + 1][1] if k + 1 < n else len(body) - first
                objs.setdefault(onum, body[first + off:first + end])
    return objs


def _ref(d, key):
    m = re.search(rb"/" + key + rb"\s+(\d+)\s+0\s+R", d)
    return int(m.group(1)) if m else None


def _dict_after(d, key):
    """取 /Key << … >> 的内层文本（处理嵌套 << >>）。"""
    m = re.search(rb"/" + key + rb"\s*<<", d)
    if not m:
        return None
    i, depth = m.end(), 1
    while i < len(d) and depth:
        if d[i:i + 2] == b"<<":
            depth += 1
            i += 2
        elif d[i:i + 2] == b">>":
            depth -= 1
            i += 2
        else:
            i += 1
    return d[m.end():i - 2]


def pdf_page_images(path):
    """返回 [(物理页号, 图片宽, 图片高, 对象号)]，不含作为 /SMask 的蒙版图。"""
    data = open(path, "rb").read()
    objs = pdf_objects(data)
    root = None
    for num, d in objs.items():
        if re.search(rb"/Type\s*/Catalog", d):
            root = num
            break
    if root is None:
        raise ValueError("PDF 中找不到 /Catalog")
    pages = []

    def walk(num):
        d = objs.get(num, b"")
        if re.search(rb"/Type\s*/Pages\b", d):
            kids = re.search(rb"/Kids\s*\[(.*?)\]", d, re.S)
            for k in re.findall(rb"(\d+)\s+0\s+R", kids.group(1) if kids else b""):
                walk(int(k))
        elif re.search(rb"/Type\s*/Page\b", d):
            pages.append(num)
    walk(_ref(objs[root], b"Pages"))
    smasks = {int(x) for d in objs.values() for x in re.findall(rb"/SMask\s+(\d+)\s+0\s+R", d)}
    out = []
    for pno, num in enumerate(pages, 1):
        d = objs[num]
        res = _dict_after(d, b"Resources")
        if res is None:
            r = _ref(d, b"Resources")
            res = objs.get(r, b"") if r else b""
        xo = _dict_after(res, b"XObject")
        if xo is None:
            r = _ref(res, b"XObject")
            xo = objs.get(r, b"") if r else b""
        for x in re.findall(rb"/[^\s/<>\[\]]+\s+(\d+)\s+0\s+R", xo):
            x = int(x)
            od = objs.get(x, b"")
            if x in smasks or not re.search(rb"/Subtype\s*/Image", od):
                continue
            w = re.search(rb"/Width\s+(\d+)", od)
            h = re.search(rb"/Height\s+(\d+)", od)
            if w and h:
                out.append((pno, int(w.group(1)), int(h.group(1)), x))
    return out, len(pages)


# ---------------------------------------------------------------- 主程序
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--json", default=os.path.join(OUT, "word_qa.json"))
    ap.add_argument("--stats", default=os.path.join(OUT, "build_stats.json"))
    ap.add_argument("--no-log", action="store_true")
    a = ap.parse_args()
    lines = []

    def out(s=""):
        lines.append(s)
        print(s)

    if not os.path.exists(a.json):
        print(f"找不到 {a.json}：先运行 report/word_export.ps1", file=sys.stderr)
        sys.exit(2)
    q = json.load(open(a.json, encoding="utf-8-sig"))
    st = json.load(open(a.stats, encoding="utf-8")) if os.path.exists(a.stats) else {}
    out(f"# Word 排版检查 | {datetime.datetime.now():%Y-%m-%d %H:%M:%S} | 数据：report/word_export.ps1 → word_qa.json")
    out(f"docx：{os.path.basename(q.get('docx', ''))}（{q.get('docx_bytes')} 字节，修改于 {q.get('docx_mtime')}）")
    out(f"Word {q.get('word_version')}；开始时宿主空闲内存 {q.get('free_memory_mb')} MB；耗时 {q.get('total_s')} s {q.get('timing')}")
    out(f"Word 进程：Quit {'成功' if q.get('word_quit') else '失败'}，进程{'已退出' if q.get('word_process_exited') else '仍在'}；"
        f"临时副本已删除，原 docx 未打开、未修改")
    if not q.get("ok"):
        out(f"[FAIL] Word 导出失败：{q.get('error')}")
        _save(a, lines)
        sys.exit(2)
    pages = q["pages"]
    out(f"域：{q.get('fields')} 个，Fields.Update 返回 {q.get('fields_update_rc')}（0 = 无错误）；目录 {q.get('tocs')} 个、"
        f"{q.get('toc_paragraphs')} 段；节 {q.get('sections')} 个；段落 {q.get('paragraphs')} 个")
    pg = q.get("page", {})
    usable = pg.get("usable_height_pt", 0)
    out(f"页面：{pg.get('width_pt')}×{pg.get('height_pt')} pt，版心高 {usable:.1f} pt")

    # ---- 1 总页数与各章起始页
    out(f"\n## 1 总页数：{pages} 页（Word ComputeStatistics，含封面与目录）")
    heads = q.get("headings") or []
    h1 = [h for h in heads if h["level"] == 1]
    if h1:
        front = h1[0]["start_page"] - 1
        out(f"封面 + 目录：{front} 页；正文与附录：{pages - front} 页（页脚页码从第一章起为 1）")
    out("| 部分 | 起始物理页 | 页脚页码 | 页数 |")
    out("|---|---|---|---|")
    for k, h in enumerate(h1):
        nxt = h1[k + 1]["start_page"] if k + 1 < len(h1) else pages + 1
        out(f"| {h['text']} | {h['start_page']} | {h['shown_page']} | {nxt - h['start_page']} |")

    # ---- 2 跨页清单
    hard, exempt = [], []
    if not q.get("checks", True):
        out("\n（word_export.ps1 带 -SkipChecks 运行：没有逐页检查数据，第 2、3 节从略）")
    pics = q.get("pictures") or []
    for p in pics:
        nt = p.get("next_text", "")
        if not RE_FIGCAP.match(nt):
            continue                    # 封面校徽等（后面不是图注）
        split = p.get("next_start_page") != p.get("para_end_page")
        if not split:
            continue
        what = (f"{'图片' if p['kind'] == 'picture' else '缺图占位框'}在第 {p['para_end_page']} 页，"
                f"图注“{nt}”在第 {p.get('next_start_page')} 页")
        if p["kind"] == "picture" and p.get("height_pt", 0) > usable * 0.95:
            exempt.append(f"图片高 {p['height_pt']:.0f} pt ≥ 版心 95%：{what}")
        else:
            hard.append(f"[图注分页] {what}")
    tabs = q.get("tables") or []
    for t in tabs:
        pt = t.get("prev_text", "")
        if t.get("prev_in_table") or not RE_TABCAP.match(pt):
            continue
        if t.get("prev_end_page") != t.get("start_page"):
            hard.append(f"[表题分页] 表题“{pt}”在第 {t.get('prev_end_page')} 页，表格首行在第 {t.get('start_page')} 页")
    nh = 0
    for h in heads:
        if h["level"] not in (2, 3) or "next_start_page" not in h:
            continue
        nh += 1
        if h["end_page"] != h["next_start_page"]:
            hard.append(f"[标题在页末] {h['level']} 级标题“{h['text']}”在第 {h['end_page']} 页最后一行，"
                        f"下一段“{h.get('next_text', '')}”在第 {h['next_start_page']} 页")
    n_figpairs = sum(1 for p in pics if RE_FIGCAP.match(p.get("next_text", "")))
    n_tabcap = sum(1 for t in tabs if not t.get("prev_in_table") and RE_TABCAP.match(t.get("prev_text", "")))
    out(f"\n## 2 跨页清单（硬性）：检查 图片/占位框 + 图注 {n_figpairs} 对、表题 + 表格 {n_tabcap} 对、二三级标题 {nh} 个 → "
        f"{len(hard)} 处" + (f"；单个对象高于一页而豁免 {len(exempt)} 处" if exempt else ""))
    for x in hard:
        out("  " + x)
    for x in exempt:
        out("  [豁免] " + x)
    if not hard and not exempt:
        out("  无")

    # ---- 3 参考项
    lead = [t for t in tabs if not t.get("prev_in_table") and t.get("prev_tail", "").endswith("：")
            and not RE_TABCAP.match(t.get("prev_text", ""))]
    lead_split = [t for t in lead if t.get("prev_end_page") != t.get("start_page")]
    row_split = [t for t in tabs if t.get("row1_start_page") is not None and t["row1_start_page"] != t.get("row1_end_page")]
    out(f"\n## 3 参考项（不判失败）")
    out(f"以“：”结尾的引导段 + 代码框 / 表格 {len(lead)} 对，分页 {len(lead_split)} 处"
        + ("：" + "；".join(f"第 {t['prev_end_page']}→{t['start_page']} 页“{t['prev_text']}”" for t in lead_split) if lead_split else ""))
    out(f"首行本身跨页的表格（长代码框或长单元格，属正常断开）{len(row_split)} 个"
        + ("：" + "、".join(f"第 {t['row1_start_page']}～{t['row1_end_page']} 页（前一段“{t.get('prev_text', '')[:16]}”）"
                           for t in row_split[:12]) if row_split else ""))
    hdr = [t for t in tabs if RE_TABCAP.match(t.get("prev_text", "")) and not t.get("prev_in_table")]
    out(f"有表题的数据表 {len(hdr)} 张，其中 Word 识别为“标题行重复”的 {sum(1 for t in hdr if t.get('header_rows_repeat'))} 张")
    big = [p for p in pics if p["kind"] == "picture" and p.get("height_pt", 0) > usable * 0.6]
    out(f"高于版心 60% 的图片 {len(big)} 张" + ("：" + "、".join(f"第 {p['page']} 页 {p['height_pt']:.0f} pt" for p in big) if big else ""))

    # ---- 4 PDF 图片清晰度
    out("\n## 4 PDF 图片清晰度（下采样超过 30% 的截图；只报告、不阻塞）")
    pdf = q.get("pdf")
    shots = st.get("shots", [])
    if not pdf or not os.path.exists(pdf):
        out("  PDF 不存在，跳过")
    elif not shots:
        out("  build_stats.json 中没有截图缩放表，跳过")
    else:
        try:
            imgs, npg = pdf_page_images(pdf)
        except Exception as e:  # noqa: BLE001
            imgs, npg = None, 0
            out(f"  PDF 解析失败：{e}")
        if imgs is not None:
            out(f"  PDF {os.path.getsize(pdf)} 字节、{npg} 页（Word 统计 {pages} 页）；图片对象 {len(imgs)} 个（不含蒙版）")
            word_pics = [p for p in pics if p["kind"] == "picture"]
            # 第 1 张是封面校徽，其后与 shots 一一对应（文档顺序）
            body_pics = word_pics[1:] if len(word_pics) == len(shots) + 1 else word_pics[-len(shots):]
            if len(body_pics) != len(shots):
                out(f"  [warn] Word 图片 {len(word_pics)} 张与截图缩放表 {len(shots)} 张对不上，按顺序尽量配对")
            by_page = {}
            for pno, w, h, num in imgs:
                by_page.setdefault(pno, []).append([w, h, num, False])
            rows, unmatched = [], []
            for s, p in zip(shots, body_pics):
                cand = [c for c in by_page.get(p["page"], []) if not c[3]]
                if not cand:
                    unmatched.append(s["shot"])
                    continue
                ar = s["height"] / s["width"]
                c = min(cand, key=lambda c: abs(c[1] / c[0] - ar))
                c[3] = True
                ratio = c[0] / s["width"]
                rows.append((s["shot"], s["fig"], s["width"], c[0], ratio, p["page"], s["width"] * 96 / s["shown"]))
            down = sorted((r for r in rows if r[4] < 1 - DOWNSAMPLE_LIMIT), key=lambda r: r[4])
            mild = [r for r in rows if 1 - DOWNSAMPLE_LIMIT <= r[4] < 0.999]
            same = [r for r in rows if r[4] >= 0.999]
            out(f"  配对 {len(rows)} 张：原样 {len(same)} 张、下采样 ≤ 30% 的 {len(mild)} 张、下采样 > 30% 的 {len(down)} 张"
                + (f"；未配对 {unmatched}" if unmatched else ""))
            if down:
                out("  | 截图 | 图号 | 原宽 px | PDF 中宽 px | 保留比例 | 物理页 |")
                out("  |---|---|---|---|---|---|")
                for r in down:
                    out(f"  | {r[0]} | {r[1]} | {r[2]} | {r[3]} | {r[4] * 100:.0f}% | {r[5]} |")
            if rows:
                ratios = sorted(r[4] for r in rows)
                out(f"  保留比例：最小 {ratios[0] * 100:.0f}%、中位 {ratios[len(ratios) // 2] * 100:.0f}%、最大 {ratios[-1] * 100:.0f}%")
                kept = [r for r in rows if r[4] >= 0.999]
                cut = [r for r in rows if r[4] < 0.999]
                if kept and cut:
                    # 有效分辨率 = 原宽 ÷ 版面显示宽（英寸，显示宽 px ÷ 96）
                    pdf_ppi = sorted(r[3] / r[2] * r[6] for r in cut)
                    out(f"  有效分辨率：原样保留的图最高 {max(r[6] for r in kept):.0f} ppi，被下采样的图最低 {min(r[6] for r in cut):.0f} ppi；"
                        f"被下采样的图在 PDF 中约 {pdf_ppi[len(pdf_ppi) // 2]:.0f} ppi——这是 Word 导出 PDF 的内置行为"
                        f"（实测在 docx 中加 doNotAutoCompressPictures 或高保真分辨率设置后，导出的 PDF 体积与各图像素宽都不变）")
    if not q.get("checks", True):
        out("\n## 结论：未做逐页检查（-SkipChecks），只导出了 PDF")
    else:
        out(f"\n## 结论：跨页硬性项 {len(hard)} 处" + ("（PASS）" if not hard else "（FAIL）"))
    _save(a, lines)
    sys.exit(1 if hard else 0)


def _save(a, lines):
    if a.no_log:
        print("\n（--no-log：未写日志）")
        return
    p = os.path.join(ROOT, "logs", "report", "word_qa.log")
    os.makedirs(os.path.dirname(p), exist_ok=True)
    txt = "\n".join(lines) + "\n"
    for real, alias in ((ROOT, "<ROOT>"), (os.path.expanduser("~"), "~")):
        txt = txt.replace(real, alias).replace(real.replace("\\", "/"), alias)
    with open(p, "w", encoding="utf-8", newline="\n") as f:
        f.write(txt)
    print(f"\n日志：{os.path.relpath(p, ROOT)}")


if __name__ == "__main__":
    main()
