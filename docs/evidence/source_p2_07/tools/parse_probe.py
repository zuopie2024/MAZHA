# -*- coding: utf-8 -*-
"""SOURCE-P2-07: parse the device site-probe log into a per-site stage table.

Input : docs/evidence/source_p2_07/probe_p2_07.log   (logcat -s M3CatVod:V)
Output: docs/evidence/source_p2_07/probe_sites.csv / .md
        docs/evidence/source_p2_07/probe_summary.txt

Only the app's own boot probe is used; no extra load is generated.
"""
import collections
import csv
import io
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
EVID = os.path.dirname(HERE)
STAGES = ["home", "category", "search", "detail", "player"]


def main() -> None:
    path = os.path.join(EVID, "probe_p2_07.log")
    text = io.open(path, "r", encoding="utf-8", errors="replace").read()
    recs = []
    for m in re.finditer(r"PROBE (\{.*?\})\s*$", text, re.M):
        try:
            recs.append(json.loads(m.group(1)))
        except Exception:
            pass
    summary = re.search(r"PROBE_SUMMARY (.*?)$", text, re.M)

    by_site = collections.OrderedDict()
    for r in recs:
        key = r.get("site_key") or "?"
        by_site.setdefault(key, {"site_key": key, "site_name": r.get("site_name", ""), "api": r.get("api", ""), "site_type": r.get("site_type", "")})
        by_site[key][r.get("stage", "?")] = r

    rows = []
    for key, site in by_site.items():
        row = {
            "site_key": key,
            "site_name": site.get("site_name", ""),
            "site_type": site.get("site_type", ""),
            "api": site.get("api", ""),
        }
        for st in STAGES:
            r = site.get(st)
            row[st] = (r or {}).get("status", "MISSING")
            row[st + "_ms"] = (r or {}).get("duration_ms", "")
            row[st + "_n"] = (r or {}).get("list_count", "")
            row[st + "_note"] = ((r or {}).get("note", "") or "")[:80]
        rows.append(row)

    if rows:
        with io.open(os.path.join(EVID, "probe_sites.csv"), "w", encoding="utf-8", newline="") as fh:
            w = csv.DictWriter(fh, fieldnames=list(rows[0].keys()))
            w.writeheader()
            w.writerows(rows)

    lines = []
    if summary:
        lines.append("PROBE_SUMMARY " + summary.group(1).strip())
    lines.append("records=%d sites=%d" % (len(recs), len(rows)))
    for st in STAGES:
        cnt = collections.Counter(r[st] for r in rows)
        lines.append("%-9s %s" % (st, dict(sorted(cnt.items(), key=lambda kv: -kv[1]))))
    with io.open(os.path.join(EVID, "probe_summary.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines) + "\n")

    md = ["| site_key | name | api | home | search | detail | player |", "|---|---|---|---|---|---|---|"]
    for r in rows:
        md.append("| %s | %s | %s | %s | %s | %s | %s |" % (r["site_key"], r["site_name"], r["api"], r["home"], r["search"], r["detail"], r["player"]))
    io.open(os.path.join(EVID, "probe_sites.md"), "w", encoding="utf-8", newline="\n").write("\n".join(md) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
