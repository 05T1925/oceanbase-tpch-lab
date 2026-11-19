#!/usr/bin/env python3
"""check_report.py --final 的自测：python report/selftest_final.py [--keep]

全部在系统临时目录中进行，不改动 report/src、evidence/screenshots、report/out（环境变量 REPORT_SRC /
REPORT_SHOTS / REPORT_OUT 指向临时副本）。需要本地文档服务：要构建两份全书 docx，每份约 1.5～2 分钟。
结果写入 logs/report/check_final_selftest.log；全部用例符合预期时退出码 0。

用例：
  A  「已改写」  各章 N.7 整节换成与要点无关的模拟文字，去标记、删提示行；缺的必选截图在副本里用同章已有截图占位
                 → 构建 docx → --final            预期 PASS
  B  「只删标记」各章只删 N.7 标题中的标记与提示行，要点原样保留 → 构建 docx → --final   预期 FAIL，且只败在“疑似未改写”
  C  「只删了一半」第 3 章只删标题中的标记、保留提示行 → 不带 --final        预期 FAIL（N.7 状态不一致）
  A' 「docx 过期」情形 A 构建后把一个源文件的修改时间改到 docx 之后 → --final   预期 FAIL（docx 早于源文件）
  R  「真实状态」report/src 原样 + report/out 中的全书 docx → --final          仅记录结果（用户改写并补图前应为 FAIL）
"""
import argparse
import datetime
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_report as br  # noqa: E402

ROOT = br.ROOT
LOG = os.path.join(ROOT, "logs", "report", "check_final_selftest.log")
MARK = "【待本人改写】"
REWRITE = """**（1）实验中遇到的重要问题或事件**

（自测用的模拟改写段落，不是报告内容。）本章实验中最让我意外的是，指导书里看似能跑通的写法，换到本环境的数据上会给出完全不同的结果；我一开始以为是自己的操作有误，反复对照之后才确认是数据分布和版本差异造成的。

**（2）如何处理**

我的做法是每得到一个结论，都用另一种独立的手段再验证一次，并把命令和输出原样保存下来，这样回头写报告时每个数字都能找到出处。

**（3）收获**

比起记住某条语法，更重要的是养成先怀疑、再验证的习惯：同一个现象往往有好几种解释，只有设计对照实验才能分辨。

**（4）建议和意见**

建议指导书在每个实验后给出预期结果和适用的版本说明，方便同学自行核对。
"""


def md5s(d):
    return {f: hashlib.md5(open(os.path.join(d, f), "rb").read()).hexdigest()
            for f in sorted(os.listdir(d)) if f.endswith(".md")}


def run(cmd, env_extra):
    env = dict(os.environ)
    for k in ("REPORT_SRC", "REPORT_SHOTS", "REPORT_OUT"):
        env.pop(k, None)
    env.update(env_extra)
    r = subprocess.run([sys.executable] + cmd, capture_output=True, text=True, encoding="utf-8",
                       errors="replace", env=env, cwd=ROOT)
    return r.returncode, (r.stdout or "") + (r.stderr or "")


def fail_items(text):
    s = text[text.find("## 结论"):] if "## 结论" in text else ""
    return [ln[4:] for ln in s.split("\n") if ln.startswith("  - ")]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--keep", action="store_true", help="保留临时目录（排查用）")
    a = ap.parse_args()
    meta = br.load_meta()
    before = md5s(br.SRC)
    tmp = tempfile.mkdtemp(prefix="p9c_selftest_")
    log = [f"# check_report --final 自测 | {datetime.datetime.now():%Y-%m-%d %H:%M:%S} | 脚本 report/selftest_final.py"]
    verdicts = []
    try:
        for c in ("A", "B", "C"):
            shutil.copytree(br.SRC, os.path.join(tmp, f"src_{c}"))
        shots = os.path.join(tmp, "shots")
        shutil.copytree(br.SHOTS, shots)
        # 必选截图缺图 → 在副本里用同章第一张已有截图占位
        _, blocks_by, _, _ = br.build_model(meta)
        filled = []
        for p in meta["parts"]:
            miss = [b["shot"] for b in blocks_by[p["label"]] if b["t"] == "fig" and not b.get("skip") and not b["path"]]
            if not miss:
                continue
            d = os.path.join(shots, p["exp"])
            have = sorted(f for f in os.listdir(d) if f.endswith(".png"))
            for sid in miss:
                shutil.copyfile(os.path.join(d, have[0]), os.path.join(d, sid + ".png"))
                filled.append(f"{sid}←{have[0]}")
        chs = [p for p in meta["parts"] if p["label"].isdigit()]
        for p in chs:
            L, f = p["label"], p["file"]
            fa = os.path.join(tmp, "src_A", f)
            s = open(fa, encoding="utf-8").read()
            i = s.index(f"## {L}.7 实验总结{MARK}")
            open(fa, "w", encoding="utf-8", newline="\n").write(s[:i] + f"## {L}.7 实验总结\n\n" + REWRITE)
            fb = os.path.join(tmp, "src_B", f)
            s = open(fb, encoding="utf-8").read().replace(f"## {L}.7 实验总结{MARK}", f"## {L}.7 实验总结")
            s2 = re.sub(r"^> 以下为素材要点[^\n]*\n\n?", "", s, flags=re.M)
            assert s2 != s, f"{f} 没有提示行"
            open(fb, "w", encoding="utf-8", newline="\n").write(s2)
        fc = os.path.join(tmp, "src_C", "ch03.md")
        s = open(fc, encoding="utf-8").read()
        open(fc, "w", encoding="utf-8", newline="\n").write(s.replace(f"## 3.7 实验总结{MARK}", "## 3.7 实验总结"))
        log.append("\n方法：全部在临时目录 <TMP> 中进行，report/src、evidence/screenshots、report/out 不动。"
                   f"\n  必选截图占位（仅副本）：{'、'.join(filled) or '无'}")

        results = {}
        for c in ("A", "B"):
            env = {"REPORT_SRC": os.path.join(tmp, f"src_{c}"), "REPORT_SHOTS": shots,
                   "REPORT_OUT": os.path.join(tmp, f"out_{c}"),
                   "DOCX_RPC_TIMEOUT": os.environ.get("DOCX_RPC_TIMEOUT") or "300"}
            os.makedirs(env["REPORT_OUT"], exist_ok=True)
            docx = os.path.join(env["REPORT_OUT"], f"case_{c}.docx")
            rc, txt = run([os.path.join(HERE, "build_report.py"), "--out", docx], env)
            summ = [ln for ln in txt.split("\n") if re.match(r"(图：|可选截图|DOCX|缺图清单|\[convert\]|  error)", ln)]
            log.append(f"\n---- 构建 {c}：exit={rc}\n" + "\n".join(summ))
            if rc != 0:
                raise RuntimeError(f"情形 {c} 的 docx 构建失败（exit={rc}），自测无法继续：\n{txt[-1500:]}")
            env.pop("DOCX_RPC_TIMEOUT")
            results[c] = run([os.path.join(HERE, "check_report.py"), "--final", "--no-log", "--docx", docx], env) + (env, docx)
        rcA, tA, envA, docxA = results["A"]
        rcB, tB, _, _ = results["B"]
        fB = fail_items(tB)
        verdicts.append(("A 已改写 → PASS", rcA == 0, f"exit={rcA}，失败项 {len(fail_items(tA))}"))
        verdicts.append(("B 只删标记 → FAIL 且只败在疑似未改写或内部术语", rcB == 1 and fB and any("疑似未改写" in x for x in fB) and all(("疑似未改写" in x) or ("内部术语" in x) for x in fB),
                         f"exit={rcB}，失败项 {len(fB)}：" + "；".join(fB[:3]) + ("…" if len(fB) > 3 else "")))
        rcC, tC = run([os.path.join(HERE, "check_report.py"), "--no-log"], {"REPORT_SRC": os.path.join(tmp, "src_C")})
        fC = fail_items(tC)
        verdicts.append(("C 只删了一半 → FAIL（状态不一致）", rcC == 1 and fC and all("N.7 状态" in x for x in fC),
                         f"exit={rcC}，失败项：" + "；".join(fC)))
        t = os.path.getmtime(docxA) + 60
        os.utime(os.path.join(envA["REPORT_SRC"], "ch05.md"), (t, t))
        rcA2, tA2 = run([os.path.join(HERE, "check_report.py"), "--final", "--no-log", "--docx", docxA], envA)
        fA2 = fail_items(tA2)
        verdicts.append(("A' docx 过期 → FAIL（docx 早于源文件）", rcA2 == 1 and fA2 and all("docx 早于" in x for x in fA2),
                         f"exit={rcA2}，失败项：" + "；".join(fA2)))
        real_docx = os.path.join(br.OUT, meta["output_full"])
        if os.path.exists(real_docx):
            rcR, tR = run([os.path.join(HERE, "check_report.py"), "--final", "--no-log"], {})
        else:
            rcR, tR = None, "（report/out 中没有全书 docx，未运行）"
        fR = fail_items(tR)

        def body(txt, full=True):
            s = txt[txt.find("## 终稿自查"):] if full and "## 终稿自查" in txt else txt
            s = s.replace("（--no-log：未写日志）", "").replace(tmp, "<TMP>").rstrip()
            return "\n".join(ln for ln in s.split("\n") if not ln.startswith("    保留："))
        log.append("\n==================== 情形 A「已改写」（预期 PASS）\n" + body(tA))
        log.append("\n==================== 情形 B「只删标记」（预期 FAIL，只败在 ③）\n" + body(tB))
        log.append("\n==================== 边界 C「只删了一半」（不带 --final，预期 FAIL）\n"
                   + "\n".join(ln for ln in tC.split("\n") if "不一致" in ln or ln.startswith(("## 结论", "  - "))))
        log.append("\n==================== 边界 A'「docx 过期」（预期 FAIL 于 ④）\n"
                   + "\n".join(ln for ln in tA2.split("\n") if "比它新" in ln or ln.startswith(("## 结论", "  - "))))
        log.append(f"\n==================== 真实状态（report/src 原样，仅记录）：exit={rcR}，失败项 {len(fR)}\n"
                   + "\n".join("  - " + x for x in fR))
    except Exception as e:  # noqa: BLE001
        verdicts.append(("自测执行", False, str(e).replace(tmp, "<TMP>")[:1500]))
    finally:
        after = md5s(br.SRC)
        verdicts.append(("report/src 在自测前后未变（md5）", before == after,
                         "一致" if before == after else f"变化：{[k for k in after if before.get(k) != after[k]]}"))
        if a.keep:
            print(f"临时目录保留：{tmp}")
        else:
            shutil.rmtree(tmp, ignore_errors=True)
    ok = all(v for _, v, _ in verdicts)
    head = ["\n## 判定"] + [f"  [{'OK' if v else 'NG'}] {name}：{why}" for name, v, why in verdicts]
    head.append(f"\n## 自测结论：{'PASS' if ok else 'FAIL'}")
    log[1:1] = head
    txt = "\n".join(log) + "\n"
    # 入库日志不留本机路径：临时目录 → <TMP>，用户目录 → ~，仓库根 → <ROOT>
    for real, alias in ((tmp, "<TMP>"), (ROOT, "<ROOT>"), (os.path.expanduser("~"), "~")):
        txt = txt.replace(real, alias).replace(real.replace("\\", "/"), alias)
    os.makedirs(os.path.dirname(LOG), exist_ok=True)
    with open(LOG, "w", encoding="utf-8", newline="\n") as f:
        f.write(txt)
    print("\n".join(head))
    print(f"\n日志：{os.path.relpath(LOG, ROOT)}")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
