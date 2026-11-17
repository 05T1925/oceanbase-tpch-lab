#!/usr/bin/env python3
"""列出 evidence/screenshots 下每张截图的宽高与放进报告后的缩放比例（只读，不改任何文件）。

报告里截图宽度 = min(原宽, 550 px)，缩放 = 显示宽 / 原宽（与 report/build_report.py 同口径）。
用法（在 Experiment/lab 下）：
    python scripts/shot_widths.py            # 全部截图，按缩放升序
    python scripts/shot_widths.py exp09      # 只看某一章的目录
    python scripts/shot_widths.py --new 30   # 只看最近 30 分钟内改动的截图（拍完立刻自查用）
宽度超过 1150 px（缩放 < 48%）的行标 ✘，建议按截图操作单第 0 节把终端调到约 105 列后重拍。
"""
import struct
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "evidence" / "screenshots"
LIMIT_PX = 1150
SHOW_PX = 550


def image_size(p: Path):
    b = p.read_bytes()
    if b[:8] == b"\x89PNG\r\n\x1a\n":
        w, h = struct.unpack(">II", b[16:24])
        return w, h
    if b[:2] == b"\xff\xd8":  # JPEG（个别截图工具会存成 JPEG 但扩展名仍是 .png）
        i = 2
        while i + 9 < len(b):
            if b[i] != 0xFF:
                i += 1
                continue
            marker = b[i + 1]
            if marker in (0xC0, 0xC1, 0xC2):
                h, w = struct.unpack(">HH", b[i + 5:i + 9])
                return w, h
            seg_len = struct.unpack(">H", b[i + 2:i + 4])[0]
            i += 2 + seg_len
    return 0, 0


def main(argv):
    sub, minutes = None, None
    args = list(argv)
    if "--new" in args:
        k = args.index("--new")
        minutes = float(args[k + 1]) if k + 1 < len(args) else 30.0
        del args[k:k + 2]
    if args:
        sub = args[0]
    base = ROOT / sub if sub else ROOT
    rows = []
    for p in sorted(base.rglob("*.png")):
        if minutes is not None and time.time() - p.stat().st_mtime > minutes * 60:
            continue
        w, h = image_size(p)
        scale = min(w, SHOW_PX) / w if w else 0.0
        rows.append((scale, p.relative_to(ROOT).as_posix(), w, h))
    if not rows:
        print("没有找到截图")
        return 0
    rows.sort()
    print(f"{'截图':<34}{'宽x高':>12}{'报告缩放':>9}")
    bad = 0
    for scale, name, w, h in rows:
        flag = "✘ 太宽" if w > LIMIT_PX else ""
        bad += bool(flag)
        print(f"{name:<34}{w:>6}x{h:<6}{scale * 100:>7.1f}%  {flag}")
    scales = sorted(r[0] for r in rows)
    mid = scales[len(scales) // 2]
    print(f"\n共 {len(rows)} 张；缩放中位数 {mid * 100:.0f}%；宽于 {LIMIT_PX} px 的 {bad} 张")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
