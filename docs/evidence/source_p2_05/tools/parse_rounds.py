# -*- coding: utf-8 -*-
"""SOURCE-P2-05: parse the 10-round aggregate-search log into tables.

Outputs (in the evidence directory):
  rounds_summary.csv     每轮会话汇总（关键词/源数/各状态计数/耗时）
  rounds_per_source.csv  每轮每源明细（耗时/状态/条数）
  rounds_scheduler.txt   调度器指标与收尾快照
"""
import io
import os
import re
import sys

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOG = os.path.join(BASE, "rounds_10.log")

ROUND_RE = re.compile(r"^### ROUND (\d+) (\d\d:\d\d:\d\d)")
SEARCH_RE = re.compile(
    r"AGG search sid=(\d+) src=(.+?) kw=(.*?) ver=(\S*) dur=(\d+)ms status=(\w+)(?: n=(\d+))?"
)
SUMMARY_RE = re.compile(
    r"AGG summary sid=(\d+) kw=(.*?) ver=(\S*) src=(\d+) hit=(\d+) empty=(\d+) "
    r"timeout=(\d+) fail=(\d+) auth=(\d+) n=(\d+) ms=(\d+)"
)


def main():
    rounds = []
    cur = {"round": 0, "clock": "", "searches": [], "summary": None, "sched": []}
    with io.open(LOG, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            line = line.rstrip("\n")
            m = ROUND_RE.match(line)
            if m:
                if cur["round"]:
                    rounds.append(cur)
                cur = {"round": int(m.group(1)), "clock": m.group(2), "searches": [], "summary": None, "sched": []}
                continue
            m = SEARCH_RE.search(line)
            if m:
                cur["searches"].append(
                    {
                        "sid": int(m.group(1)),
                        "src": m.group(2),
                        "kw": m.group(3),
                        "ver": m.group(4),
                        "dur": int(m.group(5)),
                        "status": m.group(6),
                        "n": int(m.group(7) or 0),
                    }
                )
                continue
            m = SUMMARY_RE.search(line)
            if m:
                cur["summary"] = {
                    "sid": int(m.group(1)),
                    "kw": m.group(2),
                    "ver": m.group(3),
                    "src": int(m.group(4)),
                    "hit": int(m.group(5)),
                    "empty": int(m.group(6)),
                    "timeout": int(m.group(7)),
                    "fail": int(m.group(8)),
                    "auth": int(m.group(9)),
                    "n": int(m.group(10)),
                    "ms": int(m.group(11)),
                }
                continue
            if "SPIDER " in line:
                cur["sched"].append(line.split("M3CatVod: ", 1)[-1] if "M3CatVod: " in line else line)
    if cur["round"]:
        rounds.append(cur)

    summ_path = os.path.join(BASE, "rounds_summary.csv")
    with io.open(summ_path, "w", encoding="utf-8", newline="") as fh:
        fh.write("round,clock,sid,keyword,ver,src,hit,empty,timeout,fail,auth,n,ms\n")
        for r in rounds:
            s = r["summary"]
            if not s:
                fh.write("%d,%s,,,,,,,,,,,,\n" % (r["round"], r["clock"]))
                continue
            fh.write(
                "%d,%s,%d,%s,%s,%d,%d,%d,%d,%d,%d,%d,%d\n"
                % (
                    r["round"], r["clock"], s["sid"], s["kw"], s["ver"], s["src"],
                    s["hit"], s["empty"], s["timeout"], s["fail"], s["auth"], s["n"], s["ms"],
                )
            )

    src_path = os.path.join(BASE, "rounds_per_source.csv")
    with io.open(src_path, "w", encoding="utf-8", newline="") as fh:
        fh.write("round,sid,source,status,dur_ms,n\n")
        for r in rounds:
            for s in r["searches"]:
                fh.write("%d,%d,%s,%s,%d,%d\n" % (r["round"], s["sid"], s["src"], s["status"], s["dur"], s["n"]))

    sched_path = os.path.join(BASE, "rounds_scheduler.txt")
    with io.open(sched_path, "w", encoding="utf-8", newline="\n") as fh:
        for r in rounds:
            if r["sched"]:
                fh.write("### ROUND %d\n" % r["round"])
                fh.write("\n".join(r["sched"]) + "\n")

    print("rounds=%d" % len(rounds))
    for r in rounds:
        s = r["summary"]
        if s:
            print(
                "r%02d sid=%d kw=%s src=%d hit=%d empty=%d timeout=%d fail=%d auth=%d n=%d ms=%d"
                % (r["round"], s["sid"], s["kw"], s["src"], s["hit"], s["empty"],
                   s["timeout"], s["fail"], s["auth"], s["n"], s["ms"])
            )
        else:
            print("r%02d NO_SUMMARY searches=%d" % (r["round"], len(r["searches"])))
    return 0


if __name__ == "__main__":
    sys.exit(main())
