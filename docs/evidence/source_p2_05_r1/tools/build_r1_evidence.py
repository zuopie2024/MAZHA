#!/usr/bin/env python3
"""SOURCE-P2-05-R1 evidence builder.

Reads raw logs produced on device and emits:
  - dm84_evidence.csv   : per-attempt Dm84 search evidence (keyword/quick/normal/dur/status/n)
  - perf_split.txt      : per-round foreground/background scheduler waits + phase split

Usage: python build_r1_evidence.py   (run inside docs/evidence/source_p2_05_r1)
"""
from __future__ import annotations

import csv
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
ROUNDS = HERE.parent / "source_p2_05" / "rounds_10.log"
SWEEPS = [HERE / "dm84_keywords.log", HERE / "dm84_detail.log"]

BLOCK = re.compile(r"^### (.+)$", re.M)
AGG_SUMMARY = re.compile(r"AGG summary sid=(\d+) kw=(.*?) ver=(\w+) src=(\d+) hit=(\d+) empty=(\d+) timeout=(\d+) fail=(\d+) auth=(\d+) n=(\d+) ms=(\d+)")
R_BY = re.compile(r"AGG search sid=(\d+) src=Dm84\(([^)]*)\) kw=(.*?) ver=(\w+) dur=(\d+)ms status=(\w+) n=(\d+)")


def dm84_rows() -> list[dict]:
    rows: list[dict] = []
    for path in SWEEPS:
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        chunks = BLOCK.split(text)
        # chunks = [preamble, title1, body1, title2, body2, ...]
        for i in range(1, len(chunks) - 1, 2):
            title, body = chunks[i].strip(), chunks[i + 1]
            m = R_BY.search(body)
            if not m:
                continue
            sid, name, kw, ver, dur, status, n = m.groups()
            rows.append(
                {
                    "source_log": path.name,
                    "block": title,
                    "sid": sid,
                    "source_key": "Dm84",
                    "source_name": name,
                    "keyword": kw,
                    "config_version": ver,
                    "quick_search_called": "no (repo.search quick=false)",
                    "normal_search_called": "yes",
                    "duration_ms": dur,
                    "status": status,
                    "result_count": n,
                }
            )
    return rows


def round_stats() -> list[dict]:
    text = ROUNDS.read_text(encoding="utf-8", errors="replace")
    parts = re.split(r"^### ROUND ", text, flags=re.M)[1:]
    out = []
    for seg in parts:
        head = seg.splitlines()[0].strip()
        idx = int(head.split()[0])
        fg = [int(x) for x in re.findall(r"SPIDER start key=\S+ prio=fg wait=(\d+)ms", seg)]
        bg = [int(x) for x in re.findall(r"SPIDER start key=\S+ prio=bg wait=(\d+)ms", seg)]
        to = len(re.findall(r"SPIDER timeout", seg))
        orph = len(re.findall(r"orphan=1", seg))
        starts = len(re.findall(r"SPIDER start ", seg))
        out.append(
            {
                "round": idx,
                "starts": starts,
                "fg_n": len(fg),
                "fg_avg": round(sum(fg) / len(fg)) if fg else 0,
                "fg_max": max(fg) if fg else 0,
                "bg_n": len(bg),
                "bg_avg": round(sum(bg) / len(bg)) if bg else 0,
                "bg_max": max(bg) if bg else 0,
                "timeouts": to,
                "orphans_done": orph,
                "probe_phase": "parallel" if bg else "idle",
            }
        )
    return out


def main() -> None:
    rows = dm84_rows()
    with (HERE / "dm84_evidence.csv").open("w", encoding="utf-8", newline="") as fh:
        writer = csv.DictWriter(fh, fieldnames=list(rows[0].keys()) if rows else ["sid"])
        writer.writeheader()
        writer.writerows(rows)

    stats = round_stats()
    with (HERE / "rounds_performance.csv").open("w", encoding="utf-8", newline="") as fh:
        writer = csv.DictWriter(fh, fieldnames=list(stats[0].keys()) if stats else ["round"])
        writer.writeheader()
        writer.writerows(stats)

    lines = ["# per-round scheduler split (source: docs/evidence/source_p2_05/rounds_10.log)", ""]
    for s in stats:
        lines.append(
            f"r{s['round']:>2} probe={s['probe_phase']:<8} starts={s['starts']:<3} "
            f"fg(n={s['fg_n']:<2} avg={s['fg_avg']:>5}ms max={s['fg_max']:>6}ms) "
            f"bg(n={s['bg_n']:<2} avg={s['bg_avg']:>5}ms max={s['bg_max']:>6}ms) "
            f"timeouts={s['timeouts']} orphans_done={s['orphans_done']}"
        )
    par = [s for s in stats if s["probe_phase"] == "parallel"]
    idle = [s for s in stats if s["probe_phase"] == "idle"]
    def agg(rows, key):
        vals = [r[key] for r in rows]
        return (round(sum(vals) / len(vals)) if vals else 0, max(vals) if vals else 0)
    lines += [
        "",
        f"probe-parallel rounds: {[s['round'] for s in par]}  fg_avg/max={agg(par, 'fg_avg')}",
        f"probe-idle     rounds: {[s['round'] for s in idle]}  fg_avg/max={agg(idle, 'fg_avg')}",
        "note: rounds are classified by presence of background (probe) starts inside that dump window;",
        "      an idle round can still inherit an orphan Dm84 call started in an earlier round.",
        "",
        "dm84_evidence.csv rows: %d" % len(rows),
    ]
    (HERE / "perf_split.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("dm84 rows:", len(rows))
    for s in stats:
        print(s)


if __name__ == "__main__":
    main()
