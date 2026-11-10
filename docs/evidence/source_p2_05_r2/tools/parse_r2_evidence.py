#!/usr/bin/env python3
"""SOURCE-P2-05-R2 证据解析。

输入：docs/evidence/source_p2_05_r2/*.log（adb logcat 原样抓取，tag M3CatVod/flutter）
输出：
  scenario_summary.csv   —— 每个会话一行（sid/kw/src/hit/empty/timeout/fail/busy/isolated/ms）
  scheduler_events.csv   —— 每条 SPIDER 事件（含 thread/slot/run/wait/orphan）
  concurrency_check.txt  —— 同 key 并发违例、跨 key 最大并发、busy/超时/释放统计
只用标准库；不修改任何源日志。
"""
from __future__ import annotations

import re
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[5]  # → 仓库根（M3CatVod 的上一级由调用方决定）
EV = Path(__file__).resolve().parents[1]

SUMMARY_RE = re.compile(
    r"AGG summary sid=(?P<sid>\d+) kw=(?P<kw>.*?) ver=(?P<ver>\w+) src=(?P<src>\d+) "
    r"hit=(?P<hit>\d+) empty=(?P<empty>\d+) timeout=(?P<timeout>\d+) fail=(?P<fail>\d+)"
    r"(?: busy=(?P<busy>\d+) isolated=(?P<iso>\d+))? auth=\d+ n=(?P<n>\d+) ms=(?P<ms>\d+)"
)
SEARCH_RE = re.compile(
    r"AGG search sid=(?P<sid>\d+) src=(?P<src>[^\(]+)\((?P<label>[^\)]*)\) kw=(?P<kw>.*?) "
    r"ver=(?P<ver>\w+) dur=(?P<dur>\d+)ms status=(?P<status>\w+) n=(?P<n>\d+)"
)
START_RE = re.compile(r"SPIDER start key=(?P<key>\S+) prio=(?P<prio>\w+) wait=(?P<wait>\d+)ms thread=(?P<thread>\S+)")
DONE_RE = re.compile(r"SPIDER done key=(?P<key>\S+) prio=(?P<prio>\w+) run=(?P<run>\d+)ms slot=(?P<slot>\S+) result=(?P<result>\S+)(?P<orphan> orphan=1)?")
BUSY_RE = re.compile(r"SPIDER busy key=(?P<key>\S+) prio=(?P<prio>\w+) reason=(?P<reason>\S+) since_abandon=(?P<since>\d+)ms")
TIMEOUT_RE = re.compile(r"SPIDER timeout key=(?P<key>\S+) prio=(?P<prio>\w+) wait=(?P<wait>\d+)ms budget=(?P<budget>\S+) queued_dropped=(?P<dropped>\d+)")
RELEASE_RE = re.compile(r"SPIDER released key=(?P<key>\S+) after_abandon=(?P<abandon>\d+) run=(?P<run>\d+)ms")
SNAP_RE = re.compile(r"SPIDER snapshot fg=(?P<fg>\d+) bg=(?P<bg>\d+) running=(?P<run>\d+) running_bg=(?P<rbg>\d+).*?keys=\[(?P<keys>[^\]]*)\](?: abandoned=\[(?P<ab>[^\]]*)\])?")


def strip_tag(line: str) -> str:
    # logcat 行形如 "11-10 10:43:12.123  1234  1234 I M3CatVod: <body>"
    idx = line.find("M3CatVod: ")
    if idx >= 0:
        return line[idx + len("M3CatVod: "):]
    idx = line.find("flutter : ")
    if idx >= 0:
        return line[idx + len("flutter : "):]
    return line


def main() -> None:
    logs = sorted(EV.glob("*.log"))
    sessions: dict[str, dict] = {}
    per_source: list[dict] = []
    events: list[tuple[str, str, int, dict]] = []  # (file, kind, order, fields)

    for path in logs:
        order = 0
        for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
            body = strip_tag(raw).strip()
            if not body:
                continue
            order += 1
            m = SUMMARY_RE.search(body)
            if m:
                sid = m.group("sid")
                sessions.setdefault(sid, {}).update(
                    kw=m.group("kw"), src=int(m.group("src")), hit=int(m.group("hit")),
                    empty=int(m.group("empty")), timeout=int(m.group("timeout")),
                    fail=int(m.group("fail")), busy=int(m.group("busy") or 0),
                    isolated=int(m.group("iso") or 0), n=int(m.group("n")),
                    ms=int(m.group("ms")), file=path.name,
                )
                continue
            m = SEARCH_RE.search(body)
            if m:
                per_source.append(
                    dict(sid=m.group("sid"), src=m.group("src").strip(), label=m.group("label"),
                         kw=m.group("kw"), dur=int(m.group("dur")), status=m.group("status"),
                         n=int(m.group("n")), file=path.name)
                )
                continue
            for kind, rx in (("start", START_RE), ("done", DONE_RE), ("busy", BUSY_RE),
                             ("timeout", TIMEOUT_RE), ("release", RELEASE_RE), ("snapshot", SNAP_RE)):
                m = rx.search(body)
                if m:
                    events.append((path.name, kind, order, m.groupdict()))
                    break

    # 会话表
    out = EV / "scenario_summary.csv"
    with out.open("w", encoding="utf-8", newline="") as fh:
        fh.write("sid,keyword,src,hit,empty,timeout,fail,busy,isolated,n,ms,log\n")
        for sid in sorted(sessions, key=int):
            s = sessions[sid]
            fh.write(
                f"{sid},\"{s['kw']}\",{s['src']},{s['hit']},{s['empty']},{s['timeout']},"
                f"{s['fail']},{s['busy']},{s['isolated']},{s['n']},{s['ms']},{s['file']}\n"
            )

    out = EV / "per_source.csv"
    with out.open("w", encoding="utf-8", newline="") as fh:
        fh.write("sid,source,label,dur_ms,status,count,keyword,log\n")
        for r in per_source:
            fh.write(
                f"{r['sid']},{r['src']},\"{r['label']}\",{r['dur']},{r['status']},"
                f"{r['n']},\"{r['kw']}\",{r['file']}\n"
            )

    # 并发与互斥
    open_by_key: dict[str, list[int]] = defaultdict(list)
    running = 0
    max_conc = 0
    violations: list[str] = []
    busy = timeouts = releases = 0
    for fname, kind, order, f in events:
        if kind == "start":
            key = f["key"]
            if open_by_key[key]:
                violations.append(f"same-key concurrent start: {key} in {fname} (open={open_by_key[key]})")
            open_by_key[key].append(order)
            running += 1
            max_conc = max(max_conc, running)
        elif kind == "done":
            key = f["key"]
            if open_by_key[key]:
                open_by_key[key].pop()
            running -= 1
        elif kind == "busy":
            busy += 1
        elif kind == "timeout":
            timeouts += 1
        elif kind == "release":
            releases += 1

    still_open = {k: v for k, v in open_by_key.items() if v}
    lines = [
        f"logs scanned: {len(logs)}",
        f"AGG sessions: {len(sessions)} (sid {','.join(sorted(sessions, key=int))})",
        f"per-source records: {len(per_source)}",
        f"SPIDER start/done seen; max concurrent starts = {max_conc}",
        f"busy={busy} timeout={timeouts} released={releases}",
        f"same-key concurrency violations = {len(violations)}",
        *violations,
        f"keys still open at end of logs = {still_open or '[]'}",
    ]
    (EV / "concurrency_check.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
