#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
txn_harness.py —— 第 9 章（指导书 08）多会话事务编排器

用法（在 lab/ 下，Git Bash）：
    ./.venv/Scripts/python.exe scripts/txn_harness.py --list
    ./.venv/Scripts/python.exe scripts/txn_harness.py t7_rc_dirty t7_rr_dirty
    ./.venv/Scripts/python.exe scripts/txn_harness.py --all
    # 其他章节（1.2 起）：场景模块与输出目录可换，默认仍是第 9 章
    ./.venv/Scripts/python.exe scripts/txn_harness.py --scenarios exp07_scenarios --chapter exp07 --all

设计要点（P4 任务卡"双会话编排"）：
  * 每个会话 = 一个 pymysql 连接 + 一个专属工作线程（同一连接永远只在一个线程里串行使用）。
  * 连接一律 autocommit=True（pymysql 默认是 False，会让每条语句都落在隐式事务里）；
    事务一律在步骤表里显式 BEGIN / COMMIT / ROLLBACK。
  * 每个会话另有一条"旁路"连接，只用来在被测语句**前后**各取一次服务端 NOW(6)，
    不进入被测会话的事务、不影响其快照。
  * 预期阻塞的步骤：提交给会话线程后主线程只等 wait 秒，记录"仍阻塞"，接着驱动其他会话；
    语句真正返回时由工作线程记下返回时刻，最后统一按时间排序输出。
  * 输出：logs/exp09/<场景>.md（时序表 + 人工复现步骤）、logs/exp09/<场景>.log（原始结果）、
    sql/exp09/<场景>_session1.sql / _session2.sql …（供两个终端人工复现、截图）。
  * 场景定义在 scripts/txn_scenarios.py。每个场景开头由管理连接把用到的 e09_ 行重置为已知值，
    结束时所有会话 ROLLBACK 并断开，场景之间互不影响。
"""
import argparse
import datetime as dt
import os
import queue
import sys
import threading
import time
import traceback
from concurrent.futures import ThreadPoolExecutor, TimeoutError as FutTimeout
from decimal import Decimal

import pymysql

HARNESS_VERSION = "1.2"   # 1.2：增加 --scenarios / --chapter（默认 txn_scenarios / exp09，第 9 章行为不变）
PYMYSQL_VERSION = getattr(pymysql, "VERSION_STRING", pymysql.__version__)  # pymysql.__version__ 是兼容 mysqlclient 的假版本号
LAB = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHAPTER = "exp09"   # main() 中可由 --chapter 改写
LOG_DIR = os.path.join(LAB, "logs", CHAPTER)
SQL_DIR = os.path.join(LAB, "sql", CHAPTER)

CONN = {
    "test": dict(host="127.0.0.1", port=2881, user="root@test", password="ObTest2936",
                 database="tpch_2024212936"),
    "sys": dict(host="127.0.0.1", port=2881, user="root@sys", password="", database="oceanbase"),
}
HDR_SQL = ("SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, "
           "@@transaction_isolation AS iso, NOW(6) AS srv_now")

SESSION_FILE_SUFFIX = {"s1": "session1", "s2": "session2", "s3": "session3",
                       "mon": "monitor", "sys": "sys"}
WINDOW_NAME = {"s1": "窗口1", "s2": "窗口2", "s3": "窗口4", "mon": "窗口3（监控）",   # 1.2：s3 改称窗口4，避免与监控窗口3重名（第 9 章场景未用 s3/sys）
               "sys": "窗口5（sys 租户）"}


# ----------------------------------------------------------------------------- 步骤 DSL
class Step:
    def __init__(self, kind, sess=None, sql=None, block=False, wait=None, exp=None, note="",
                 save=None, manual=None, timeout=None, secs=None):
        self.kind = kind            # sql | sleep | join | disconnect | connect
        self.sess = sess
        self.sql = sql
        self.block = block          # 预期阻塞
        self.wait = wait            # 预期阻塞时主线程等待的秒数
        self.exp = exp              # 预期：('err',code) ('ok',) ('val',x) ('rows',n) ('rc',n) ('block',)
        self.note = note
        self.save = save            # 把结果第一行第一列存为变量，后续 SQL 用 {name} 引用
        self.manual = manual        # 人工复现时用的 SQL（替代含 {var} 的模板）
        self.timeout = timeout      # 非阻塞步骤的最长等待（超过视为意外阻塞）
        self.secs = secs            # sleep 秒数 / join 超时


def S(sess, sql, block=False, wait=None, exp=None, note="", save=None, manual=None, timeout=None):
    return Step("sql", sess, sql, block, wait if wait is not None else (3 if block else None),
                exp, note, save, manual, timeout)


def HDR(sess, note="会话身份与隔离级别"):
    return S(sess, HDR_SQL, note=note)


def SLEEP(secs, note=""):
    return Step("sleep", secs=secs, note=note)


def JOIN(sess, secs=60, note="等待该会话被阻塞的语句返回"):
    return Step("join", sess=sess, secs=secs, note=note)


def DISCONNECT(sess, note="断开连接（不提交）"):
    return Step("disconnect", sess=sess, note=note)


def CONNECT(sess, note="重新建立连接"):
    return Step("connect", sess=sess, note=note)


class Scenario:
    def __init__(self, name, title, purpose, sessions, steps, setup=(), teardown=(),
                 conclusion_hint="", tenant=None):
        self.name = name
        self.title = title
        self.purpose = purpose
        self.sessions = sessions    # {label: 说明}；label 为 s1/s2/s3/mon/sys
        self.steps = list(steps)
        self.setup = list(setup)
        self.teardown = list(teardown)
        self.conclusion_hint = conclusion_hint
        self.tenant = tenant or {}  # {label: 'sys'|'test'}


# ----------------------------------------------------------------------------- 工具
def now_cli():
    return time.time()


def fmt_cli(ts):
    return dt.datetime.fromtimestamp(ts).strftime("%H:%M:%S.%f")[:-3]


def fmt_val(v):
    if v is None:
        return "NULL"
    if isinstance(v, Decimal):
        return str(v)
    if isinstance(v, dt.datetime):
        return v.strftime("%Y-%m-%d %H:%M:%S.%f")
    if isinstance(v, (bytes, bytearray)):
        try:
            return v.decode("utf-8")
        except Exception:
            return v.hex()
    return str(v)


def srv_time(v):
    """NOW(6) 的值只显示 时:分:秒.微秒"""
    if isinstance(v, dt.datetime):
        return v.strftime("%H:%M:%S.%f")
    return fmt_val(v)


def md_escape(s):
    return str(s).replace("|", "\\|").replace("\n", " ")


def connect(tenant):
    p = dict(CONN[tenant])
    return pymysql.connect(autocommit=True, charset="utf8mb4", connect_timeout=10, **p)


# ----------------------------------------------------------------------------- 会话
class Session:
    def __init__(self, label, tenant="test"):
        self.label = label
        self.tenant = tenant
        self.ex = ThreadPoolExecutor(max_workers=1, thread_name_prefix=f"sess-{label}")
        self.conn = None
        self.side = None
        self.pending = None         # (step_no, future)
        self.header = None
        self.closed = True

    # 以下 _xxx 方法只在会话线程里执行
    def _connect(self):
        self.conn = connect(self.tenant)
        self.side = connect(self.tenant)
        cur = self.conn.cursor()
        cur.execute("SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation, NOW(6), "
                    "CURRENT_USER(), DATABASE(), VERSION()")
        r = cur.fetchone()
        cur2 = self.side.cursor()
        cur2.execute("SELECT CONNECTION_ID()")
        side_id = cur2.fetchone()[0]
        self.closed = False
        return dict(conn_id=r[0], autocommit=r[1], iso=r[2], srv_now=r[3], user=r[4], db=r[5],
                    version=r[6], side_conn_id=side_id, cli=now_cli())

    def _now6(self):
        try:
            c = self.side.cursor()
            c.execute("SELECT NOW(6)")
            return c.fetchone()[0]
        except Exception as e:  # 旁路连接出问题不影响被测语句
            return f"<side err {e!r}>"

    def _exec(self, sql):
        rec = dict(sql=sql)
        rec["srv_before"] = self._now6()
        rec["cli_start"] = now_cli()
        t0 = time.perf_counter()
        try:
            cur = self.conn.cursor()
            cur.execute(sql)
            if cur.description:
                rec["cols"] = [d[0] for d in cur.description]
                rec["rows"] = [tuple(r) for r in cur.fetchall()]
            rec["rowcount"] = cur.rowcount
            info = getattr(getattr(cur, "_result", None), "message", None)
            if info:
                rec["info"] = info.decode() if isinstance(info, (bytes, bytearray)) else str(info)
        except pymysql.err.MySQLError as e:
            code = e.args[0] if e.args else -1
            msg = e.args[1] if len(e.args) > 1 else str(e)
            rec["err"] = (code, msg)
        except Exception as e:
            rec["err"] = (-1, repr(e))
        rec["elapsed"] = time.perf_counter() - t0
        rec["cli_end"] = now_cli()
        rec["srv_after"] = self._now6()
        return rec

    def _close(self):
        out = []
        for c in (self.conn, self.side):
            try:
                if c is not None:
                    c.close()
            except Exception as e:
                out.append(repr(e))
        self.conn = self.side = None
        self.closed = True
        return out

    # 主线程调用
    def connect(self):
        return self.ex.submit(self._connect)

    def submit(self, sql):
        return self.ex.submit(self._exec, sql)

    def close(self):
        return self.ex.submit(self._close)


# ----------------------------------------------------------------------------- 结果摘要
def summarize(rec, maxrows=6):
    if rec is None:
        return "（无结果）"
    if "err" in rec:
        return f"**ERROR {rec['err'][0]}**: {rec['err'][1]}"
    if "rows" in rec:
        rows = rec["rows"]
        cols = rec["cols"]
        if len(rows) == 0:
            return f"Empty set（列：{', '.join(cols)}）"
        if len(cols) == 1 and len(rows) == 1:
            return f"{cols[0]} = {fmt_val(rows[0][0])}"
        parts = []
        for r in rows[:maxrows]:
            parts.append("(" + ", ".join(fmt_val(v) for v in r) + ")")
        more = f" …共 {len(rows)} 行" if len(rows) > maxrows else f"（{len(rows)} 行）"
        return f"[{', '.join(cols)}] " + " ".join(parts) + more
    s = f"OK, rowcount={rec.get('rowcount')}"
    if rec.get("info"):
        s += f"（{rec['info']}）"
    return s


def check(exp, rec, blocked_beyond_wait):
    if exp is None:
        return ""
    kind = exp[0]
    if rec is None:
        return "✘（无结果）"
    if kind == "err":
        ok = "err" in rec and rec["err"][0] == exp[1]
    elif kind == "ok":
        ok = "err" not in rec
    elif kind == "val":
        ok = ("rows" in rec and rec["rows"] and fmt_val(rec["rows"][0][0]) == fmt_val(exp[1]))
    elif kind == "rows":
        ok = "rows" in rec and len(rec["rows"]) == exp[1]
    elif kind == "rc":
        ok = "err" not in rec and rec.get("rowcount") == exp[1]
    elif kind == "block":
        ok = blocked_beyond_wait or rec.get("elapsed", 0) > 0.5
    else:
        ok = False
    return "✔" if ok else "✘"


def exp_text(exp):
    if exp is None:
        return ""
    k = exp[0]
    return {"err": lambda: f"报错 {exp[1]}", "ok": lambda: "成功",
            "val": lambda: f"= {fmt_val(exp[1])}", "rows": lambda: f"{exp[1]} 行",
            "rc": lambda: f"影响 {exp[1]} 行", "block": lambda: "阻塞"}[k]()


# ----------------------------------------------------------------------------- 运行
class Runner:
    def __init__(self, sc):
        self.sc = sc
        self.events = []        # 每个事件一个 dict，最后按 t 排序
        self.step_results = {}  # step_no -> dict(rec=, blocked=, probe=)
        self.ctx = {}
        self.sessions = {}
        self.admin = None
        self.setup_log = []
        self.teardown_log = []
        self.headers = {}
        self.errors = []
        self.t_begin = None

    def admin_now(self):
        c = self.admin.cursor()
        c.execute("SELECT NOW(6)")
        return c.fetchone()[0]

    def admin_exec(self, sql, logbuf):
        rec = dict(sql=sql, cli_start=now_cli())
        t0 = time.perf_counter()
        try:
            c = self.admin.cursor()
            c.execute(sql)
            if c.description:
                rec["cols"] = [d[0] for d in c.description]
                rec["rows"] = [tuple(r) for r in c.fetchall()]
            rec["rowcount"] = c.rowcount
        except pymysql.err.MySQLError as e:
            rec["err"] = (e.args[0], e.args[1] if len(e.args) > 1 else str(e))
        rec["elapsed"] = time.perf_counter() - t0
        logbuf.append(rec)
        return rec

    def render(self, sql):
        try:
            return sql.format(**self.ctx) if "{" in sql else sql
        except KeyError as e:
            raise RuntimeError(f"SQL 引用了未保存的变量 {e}: {sql}")

    def record_completion(self, no, step, rec, blocked_beyond_wait):
        self.step_results[no]["rec"] = rec
        self.step_results[no]["blocked"] = blocked_beyond_wait
        if step.save and rec and rec.get("rows"):
            self.ctx[step.save] = fmt_val(rec["rows"][0][0])
        ev = dict(t=rec["cli_end"] if blocked_beyond_wait else rec["cli_start"],
                  kind="done" if blocked_beyond_wait else "sql", no=no, step=step, rec=rec)
        self.events.append(ev)

    def collect_pending(self, label, timeout):
        s = self.sessions[label]
        if not s.pending:
            return
        no, fut = s.pending
        step = self.step_results[no]["step"]
        try:
            rec = fut.result(timeout=timeout)
            self.record_completion(no, step, rec, True)
        except FutTimeout:
            self.events.append(dict(t=now_cli(), kind="info", sess=label,
                                    text=f"步骤 {no} 在 {timeout} s 内仍未返回（放弃等待）"))
            self.errors.append(f"步骤 {no} 未返回")
            return
        s.pending = None

    def run(self):
        sc = self.sc
        self.t_begin = now_cli()
        self.admin = connect("test")
        c = self.admin.cursor()
        c.execute("SELECT NOW(6), VERSION(), CONNECTION_ID()")
        self.admin_info = c.fetchone()
        for sql in sc.setup:
            self.admin_exec(sql, self.setup_log)
        # 建立会话
        for label in sc.sessions:
            tenant = sc.tenant.get(label, "sys" if label == "sys" else "test")
            s = Session(label, tenant)
            self.sessions[label] = s
            self.headers[label] = s.connect().result(timeout=20)
        # 执行步骤
        for no, step in enumerate(sc.steps, 1):
            self.step_results[no] = dict(step=step, rec=None, blocked=False)
            if step.kind == "sleep":
                t = now_cli()
                srv = self.admin_now()
                time.sleep(step.secs)
                self.events.append(dict(t=t, kind="sleep", no=no, step=step, srv=srv))
                continue
            if step.kind == "join":
                t = now_cli()
                self.events.append(dict(t=t, kind="join", no=no, step=step, srv=self.admin_now()))
                self.collect_pending(step.sess, step.secs)
                continue
            if step.kind == "disconnect":
                s = self.sessions[step.sess]
                if s.pending:
                    self.collect_pending(step.sess, 60)
                t = now_cli()
                srv = self.admin_now()
                s.close().result(timeout=20)
                self.events.append(dict(t=t, kind="disconnect", no=no, step=step, srv=srv))
                continue
            if step.kind == "connect":
                s = self.sessions[step.sess]
                t = now_cli()
                h = s.connect().result(timeout=20)
                self.headers[step.sess + f"@步骤{no}"] = h
                self.events.append(dict(t=t, kind="connect", no=no, step=step, hdr=h))
                continue
            # SQL 步骤
            s = self.sessions[step.sess]
            if s.pending:   # 该会话还有被阻塞的语句：真实终端里也敲不了新命令，先等它
                self.events.append(dict(t=now_cli(), kind="info", sess=step.sess,
                                        text=f"步骤 {no} 之前先等待本会话被阻塞的步骤 {s.pending[0]} 返回"))
                self.collect_pending(step.sess, 120)
            sql = self.render(step.sql)
            submit_t = now_cli()
            fut = s.submit(sql)
            if step.block:
                try:
                    rec = fut.result(timeout=step.wait)
                    self.record_completion(no, step, rec, False)
                except FutTimeout:
                    probe_t = now_cli()
                    self.step_results[no]["probe"] = probe_t
                    self.events.append(dict(t=submit_t, kind="start", no=no, step=step,
                                            sql=sql))
                    self.events.append(dict(t=probe_t, kind="probe", no=no, step=step,
                                            srv=self.admin_now(), waited=step.wait))
                    s.pending = (no, fut)
            else:
                lim = step.timeout or 30
                try:
                    rec = fut.result(timeout=lim)
                    self.record_completion(no, step, rec, False)
                except FutTimeout:
                    probe_t = now_cli()
                    self.errors.append(f"步骤 {no} 意外阻塞超过 {lim} s")
                    self.events.append(dict(t=submit_t, kind="start", no=no, step=step, sql=sql))
                    self.events.append(dict(t=probe_t, kind="probe", no=no, step=step,
                                            srv=self.admin_now(), waited=lim, unexpected=True))
                    s.pending = (no, fut)
        # 收尾：等所有挂起语句，ROLLBACK 并断开
        for label, s in self.sessions.items():
            if s.pending:
                self.collect_pending(label, 120)
        self.final_rollback = {}
        for label, s in self.sessions.items():
            if not s.closed:
                rec = s.submit("ROLLBACK").result(timeout=30)
                self.final_rollback[label] = summarize(rec)
                s.close().result(timeout=20)
            s.ex.shutdown(wait=False)
        for sql in sc.teardown:
            self.admin_exec(sql, self.teardown_log)
        self.admin.close()
        self.t_end = now_cli()

    # ------------------------------------------------------------------------- 输出
    def write(self):
        sc = self.sc
        os.makedirs(LOG_DIR, exist_ok=True)
        os.makedirs(SQL_DIR, exist_ok=True)
        md, log = [], []
        ver = self.admin_info[1]
        md.append(f"# {sc.name} · {sc.title}\n")
        md.append(f"- 目的：{sc.purpose}")
        md.append(f"- 运行：{fmt_cli(self.t_begin)} ～ {fmt_cli(self.t_end)}（宿主机 {dt.datetime.fromtimestamp(self.t_begin):%Y-%m-%d}）"
                  f" ｜ harness {HARNESS_VERSION}（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql {PYMYSQL_VERSION}"
                  f" ｜ 服务器 {ver} ｜ 管理连接 CONNECTION_ID={self.admin_info[2]}")
        md.append("- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；"
                  "**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。"
                  "阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。")
        md.append("- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、"
                  + "、".join(f"`sql/{CHAPTER}/{sc.name}_{SESSION_FILE_SUFFIX[l]}.sql`" for l in sc.sessions) + "\n")

        md.append("## 会话\n")
        md.append("| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |")
        md.append("|---|---|---|---|---|---|---|---|")
        for label, desc in sc.sessions.items():
            h = self.headers[label]
            md.append(f"| {label} | {WINDOW_NAME[label]} | {h['conn_id']} | {h['side_conn_id']} | {h['user']} | "
                      f"{h['autocommit']} | {h['iso']} | {md_escape(desc)} |")
        for k, h in self.headers.items():
            if "@" in k:
                md.append(f"| {k} | 重连 | {h['conn_id']} | {h['side_conn_id']} | {h['user']} | {h['autocommit']} | {h['iso']} | 重新连接后的同一角色 |")
        md.append("")

        if self.setup_log:
            md.append("## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）\n")
            for r in self.setup_log:
                md.append(f"- `{md_escape(r['sql'])}` → {md_escape(summarize(r))}")
            md.append("")

        md.append("## 时序表\n")
        md.append("| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |")
        md.append("|---|---|---|---|---|---|---|---|---|---|---|")
        nok = nbad = 0
        for ev in sorted(self.events, key=lambda e: e["t"]):
            k = ev["kind"]
            t = fmt_cli(ev["t"])
            if k == "sql":
                st, rec = ev["step"], ev["rec"]
                ck = check(st.exp, rec, False)
                nok += ck == "✔"
                nbad += ck == "✘"
                blk = ""
                if st.block:
                    blk = f"（在 {st.wait} s 探测窗口内返回）"
                md.append(f"| {ev['no']} | {t} | {st.sess} | {md_escape(st.note)} | `{md_escape(rec['sql'])}` | {srv_time(rec['srv_before'])} | "
                          f"{srv_time(rec['srv_after'])} | {md_escape(summarize(rec))} | {rec['elapsed']:.3f} s {blk} | "
                          f"{exp_text(st.exp)} | {ck} |")
            elif k == "start":
                st = ev["step"]
                md.append(f"| {ev['no']} | {t} | {st.sess} | {md_escape(st.note)} | `{md_escape(ev['sql'])}` | （见返回行） |  | ⏳ 已发出，等待中 |  | "
                          f"{exp_text(st.exp)} |  |")
            elif k == "probe":
                st = ev["step"]
                tag = "⚠️ 意外阻塞" if ev.get("unexpected") else "仍阻塞"
                md.append(f"| {ev['no']}… | {t} | {st.sess} |  | （主线程探测） | {srv_time(ev['srv'])} |  | {tag}：已等 {ev['waited']} s |  |  |  |")
            elif k == "done":
                st, rec = ev["step"], ev["rec"]
                ck = check(st.exp, rec, True)
                nok += ck == "✔"
                nbad += ck == "✘"
                srvd = ""
                if isinstance(rec["srv_before"], dt.datetime) and isinstance(rec["srv_after"], dt.datetime):
                    srvd = f"（服务端 {(rec['srv_after'] - rec['srv_before']).total_seconds():.6f} s）"
                md.append(f"| {ev['no']}↩ | {t} | {st.sess} | {md_escape(st.note)} | 步骤 {ev['no']} 返回 | {srv_time(rec['srv_before'])} | "
                          f"{srv_time(rec['srv_after'])} | {md_escape(summarize(rec))} | 阻塞 {rec['elapsed']:.3f} s{srvd} | "
                          f"{exp_text(st.exp)} | {ck} |")
            elif k == "sleep":
                md.append(f"| {ev['no']} | {t} | — | {md_escape(ev['step'].note)} | 主线程等待 {ev['step'].secs} s | {srv_time(ev['srv'])} |  |  |  |  |  |")
            elif k == "join":
                md.append(f"| {ev['no']} | {t} | {ev['step'].sess} |  | 等待本会话挂起的语句返回 | {srv_time(ev['srv'])} |  |  |  |  |  |")
            elif k == "disconnect":
                md.append(f"| {ev['no']} | {t} | {ev['step'].sess} | {md_escape(ev['step'].note)} | **断开连接** | {srv_time(ev['srv'])} |  |  |  |  |  |")
            elif k == "connect":
                h = ev["hdr"]
                md.append(f"| {ev['no']} | {t} | {ev['step'].sess} |  | **重新连接** | {srv_time(h['srv_now'])} |  | "
                          f"CONNECTION_ID={h['conn_id']}, autocommit={h['autocommit']}, iso={h['iso']} |  |  |  |")
            elif k == "info":
                md.append(f"| · | {t} | {ev['sess']} | {md_escape(ev['text'])} |  |  |  |  |  |  |  |")
        md.append("")
        md.append("## 自动小结\n")
        md.append(f"- 预期核对：{nok} ✔ / {nbad} ✘" + ("（✘ 表示实测与预期不同，需在 notes 中分析）" if nbad else ""))
        for no, r in self.step_results.items():
            st, rec = r["step"], r["rec"]
            if st.kind == "sql" and rec and (r.get("blocked") or (st.block and rec["elapsed"] > 0.3)):
                srvd = ""
                if isinstance(rec["srv_before"], dt.datetime) and isinstance(rec["srv_after"], dt.datetime):
                    srvd = f"，服务端 {(rec['srv_after'] - rec['srv_before']).total_seconds():.6f} s"
                md.append(f"- 步骤 {no}（{st.sess}）阻塞 {rec['elapsed']:.3f} s{srvd}，结果：{md_escape(summarize(rec))}")
        if self.final_rollback:
            md.append("- 场景结束时各会话 ROLLBACK：" + "；".join(f"{k} → {md_escape(v)}" for k, v in self.final_rollback.items()))
        if self.teardown_log:
            md.append("- 清理（管理连接）：" + "；".join(f"`{md_escape(r['sql'])}` → {md_escape(summarize(r))}" for r in self.teardown_log))
        if self.errors:
            md.append("- ⚠️ 编排异常：" + "；".join(self.errors))
        if sc.conclusion_hint:
            md.append(f"- 观察要点：{sc.conclusion_hint}")
        md.append("")

        # 人工复现步骤
        md.append("## 人工复现步骤（供截图）\n")
        md.append("开 " + str(len(sc.sessions)) + " 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 "
                  + "；".join(f"{WINDOW_NAME[l]}：`bash scripts/ob_sql.sh{' sys' if (sc.tenant.get(l) == 'sys' or l == 'sys') else ''}`" for l in sc.sessions)
                  + "。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。"
                  "obclient 的 autocommit 默认就是 1，与 harness 一致。\n")
        md.append("| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |")
        md.append("|---|---|---|---|---|")
        if sc.setup:
            md.append(f"| 0 | {WINDOW_NAME[list(sc.sessions)[0]]} | 准备数据（自动提交） | " + "<br>".join(f"`{md_escape(x)};`" for x in sc.setup) + " |  |")
        for no, r in self.step_results.items():
            st, rec = r["step"], r["rec"]
            if st.kind == "sql":
                sql = st.manual or st.sql
                obs = summarize(rec, maxrows=3) if rec else "（未返回）"
                if r.get("blocked") or (st.block and rec and rec["elapsed"] > 0.3):
                    obs = f"**光标停住（阻塞）**；{rec['elapsed']:.1f} s 后返回：{obs}" if rec else "阻塞"
                md.append(f"| {no} | {WINDOW_NAME[st.sess]} | {md_escape(st.note)} | `{md_escape(sql)};` | {md_escape(obs)} |")
            elif st.kind == "sleep":
                md.append(f"| {no} | — | {md_escape(st.note)} | 等待约 {st.secs} s | |")
            elif st.kind == "join":
                md.append(f"| {no} | {WINDOW_NAME[st.sess]} |  | 等该窗口被阻塞的语句返回 | |")
            elif st.kind == "disconnect":
                md.append(f"| {no} | {WINDOW_NAME[st.sess]} | {md_escape(st.note)} | 输入 `exit` 退出 obclient（不提交） | |")
            elif st.kind == "connect":
                md.append(f"| {no} | {WINDOW_NAME[st.sess]} |  | 重新运行 `bash scripts/ob_sql.sh` | |")
        if sc.teardown:
            md.append(f"| 末 | {WINDOW_NAME[list(sc.sessions)[0]]} | 清理 | " + "<br>".join(f"`{md_escape(x)};`" for x in sc.teardown) + " |  |")
        md.append("")
        with open(os.path.join(LOG_DIR, sc.name + ".md"), "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(md))

        # 原始日志
        log.append(f"-- txn_harness {HARNESS_VERSION} | scenario={sc.name} | start={dt.datetime.fromtimestamp(self.t_begin):%Y-%m-%d %H:%M:%S.%f}"
                   f" | end={dt.datetime.fromtimestamp(self.t_end):%Y-%m-%d %H:%M:%S.%f} | server={ver} | pymysql={PYMYSQL_VERSION}")
        for label, h in self.headers.items():
            log.append(f"-- session {label}: " + ", ".join(f"{k}={fmt_val(v) if k != 'cli' else fmt_cli(v)}" for k, v in h.items()))
        for r in self.setup_log:
            log.append(f"[setup] {r['sql']}\n        -> {summarize(r, 50)} ({r['elapsed']:.3f} s)")
        for ev in sorted(self.events, key=lambda e: e["t"]):
            k = ev["kind"]
            t = fmt_cli(ev["t"])
            if k in ("sql", "done"):
                rec = ev["rec"]
                tag = "RET " if k == "done" else ""
                log.append(f"[{t}] #{ev['no']} {ev['step'].sess} {tag}{rec['sql']}")
                log.append(f"    srv_before={fmt_val(rec['srv_before'])} srv_after={fmt_val(rec['srv_after'])} "
                           f"cli_start={fmt_cli(rec['cli_start'])} cli_end={fmt_cli(rec['cli_end'])} elapsed={rec['elapsed']:.6f}s")
                if "err" in rec:
                    log.append(f"    ERROR {rec['err'][0]}: {rec['err'][1]}")
                elif "rows" in rec:
                    log.append("    cols: " + " | ".join(rec["cols"]))
                    for row in rec["rows"][:200]:
                        log.append("    " + " | ".join(fmt_val(v) for v in row))
                    log.append(f"    ({len(rec['rows'])} rows)")
                else:
                    log.append(f"    OK rowcount={rec.get('rowcount')} info={rec.get('info', '')}")
            elif k == "start":
                log.append(f"[{t}] #{ev['no']} {ev['step'].sess} {ev['sql']}    -- 已发出（预期阻塞）")
            elif k == "probe":
                log.append(f"[{t}] #{ev['no']}… still blocked after {ev['waited']} s (srv {fmt_val(ev['srv'])})")
            elif k == "sleep":
                log.append(f"[{t}] #{ev['no']} sleep {ev['step'].secs}s (srv {fmt_val(ev['srv'])}) {ev['step'].note}")
            elif k == "join":
                log.append(f"[{t}] #{ev['no']} join {ev['step'].sess}")
            elif k == "disconnect":
                log.append(f"[{t}] #{ev['no']} disconnect {ev['step'].sess} (srv {fmt_val(ev['srv'])})")
            elif k == "connect":
                log.append(f"[{t}] #{ev['no']} connect {ev['step'].sess} -> {ev['hdr']}")
            elif k == "info":
                log.append(f"[{t}] info {ev['sess']}: {ev['text']}")
        for k, v in getattr(self, "final_rollback", {}).items():
            log.append(f"[final] {k} ROLLBACK -> {v}")
        for r in self.teardown_log:
            log.append(f"[teardown] {r['sql']}\n        -> {summarize(r, 50)} ({r['elapsed']:.3f} s)")
        if self.errors:
            log.append("[harness] " + "; ".join(self.errors))
        log.append(f"-- checks: {nok} ok / {nbad} mismatch")
        with open(os.path.join(LOG_DIR, sc.name + ".log"), "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(log) + "\n")

        # 每个会话一份人工复现 SQL
        for label, desc in sc.sessions.items():
            lines = [f"-- {sc.name} · {sc.title} —— {label}（{WINDOW_NAME[label]}）：{desc}",
                     "-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/" + CHAPTER + "/" + sc.name + ".md 末尾表格的步骤号，",
                     "-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。",
                     "SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();",
                     "SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;"]
            if label == list(sc.sessions)[0] and sc.setup:
                lines.append("-- [步骤 0] 准备数据（自动提交）")
                lines += [x + ";" for x in sc.setup]
            for no, r in self.step_results.items():
                st = r["step"]
                if st.kind == "sql" and st.sess == label:
                    tag = []
                    if st.block:
                        tag.append("预期阻塞")
                    if st.exp:
                        tag.append("预期：" + exp_text(st.exp))
                    if st.note:
                        tag.append(st.note)
                    lines.append(f"-- [步骤 {no}] " + "；".join(tag))
                    lines.append((st.manual or st.sql) + ";")
                elif st.kind == "disconnect" and st.sess == label:
                    lines.append(f"-- [步骤 {no}] 输入 exit 退出（不提交），再重新运行 bash scripts/ob_sql.sh")
            if label == list(sc.sessions)[0] and sc.teardown:
                lines.append("-- [收尾] 清理")
                lines += [x + ";" for x in sc.teardown]
            fn = os.path.join(SQL_DIR, f"{sc.name}_{SESSION_FILE_SUFFIX[label]}.sql")
            with open(fn, "w", encoding="utf-8", newline="\n") as f:
                f.write("\n".join(lines) + "\n")
        return nok, nbad


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    global CHAPTER, LOG_DIR, SQL_DIR
    import importlib
    ap = argparse.ArgumentParser()
    ap.add_argument("names", nargs="*")
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--scenarios", default="txn_scenarios", help="场景模块名（scripts/ 下），默认第 9 章 txn_scenarios")
    ap.add_argument("--chapter", default="exp09", help="输出目录 logs/<chapter>、sql/<chapter>，默认 exp09")
    a = ap.parse_args()
    CHAPTER = a.chapter
    LOG_DIR = os.path.join(LAB, "logs", CHAPTER)
    SQL_DIR = os.path.join(LAB, "sql", CHAPTER)
    scs = importlib.import_module(a.scenarios).SCENARIOS
    if a.list:
        for k, v in scs.items():
            print(f"{k:32s} {v.title}")
        return 0
    names = list(scs) if a.all else a.names
    rc = 0
    for n in names:
        if n not in scs:
            print(f"未知场景: {n}")
            rc = 2
            continue
        print(f"== {n}: {scs[n].title}")
        r = Runner(scs[n])
        try:
            r.run()
        except Exception:
            traceback.print_exc()
            rc = 1
            continue
        ok, bad = r.write()
        print(f"   checks {ok} ok / {bad} mismatch; errors={r.errors} -> logs/{CHAPTER}/{n}.md")
    return rc


if __name__ == "__main__":
    sys.exit(main())
