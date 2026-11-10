# -*- coding: utf-8 -*-
"""SOURCE-P2-06-3-0: 解析冷启动探针日志 → 逐站五阶段状态表（只读）。

输入: docs/evidence/source_p2_06_3_0/probe_p2_06_3_0.log
输出: docs/evidence/source_p2_06_3_0/probe_sites.csv
      docs/evidence/source_p2_06_3_0/probe_sites.md
"""
import csv
import io
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
EVID = os.path.dirname(HERE)

STAGES = ["instantiate", "init", "home", "category", "search", "detail", "player"]


def main():
    path = os.path.join(EVID, "probe_p2_06_3_0.log")
    records = []
    summary = ""
    with io.open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            idx = line.find("PROBE ")
            if idx >= 0:
                payload = line[idx + len("PROBE "):].strip()
                if payload.startswith("SUMMARY") or "PROBE_SUMMARY" in line:
                    continue
                try:
                    records.append(json.loads(payload))
                except Exception:
                    continue
            if "PROBE_SUMMARY" in line:
                summary = line.strip()

    by_site = {}
    order = []
    for r in records:
        site = r.get("site_key") or r.get("site") or ""
        if site not in by_site:
            by_site[site] = {"site": site, "name": r.get("site_name", ""), "stages": {}}
            order.append(site)
        st = r.get("stage") or ""
        by_site[site]["stages"][st] = {
            "status": r.get("status", ""),
            "dur": r.get("duration_ms", ""),
            "note": (r.get("note") or r.get("exception_message") or r.get("exception_type") or "")[:110],
            "n": r.get("list_count", "") or r.get("vod_id_count", ""),
            "keyword": (r.get("keyword") or "")[:40],
        }

    rows = []
    for site in order:
        item = by_site[site]
        row = {"site": site, "name": item["name"]}
        for st in STAGES:
            s = item["stages"].get(st) or {}
            row[st] = s.get("status", "")
            row[st + "_dur"] = s.get("dur", "")
            row[st + "_n"] = s.get("n", "")
            row[st + "_kw"] = s.get("keyword", "")
            row[st + "_note"] = s.get("note", "")
        rows.append(row)

    fields = ["site", "name"]
    for st in STAGES:
        fields += [st, st + "_dur", st + "_n", st + "_kw", st + "_note"]
    with io.open(os.path.join(EVID, "probe_sites.csv"), "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        w.writerows(rows)

    md = ["| # | site | name | home | category | search | detail | player |", "|---|---|---|---|---|---|---|---|"]
    for i, r in enumerate(rows, 1):
        md.append("| %d | %s | %s | %s | %s | %s | %s | %s |" % (
            i, r["site"], r["name"], r["home"], r["category"], r["search"], r["detail"], r["player"]))
    with io.open(os.path.join(EVID, "probe_sites.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(md) + "\n\n" + (summary or "") + "\n")
    print("sites=%d records=%d" % (len(rows), len(records)))
    print(summary)


if __name__ == "__main__":
    main()

