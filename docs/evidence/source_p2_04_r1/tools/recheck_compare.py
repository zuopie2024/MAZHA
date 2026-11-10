# -*- coding: utf-8 -*-
"""SOURCE-P2-04-R1: compare the P2-04 probe run with the R1 re-run.

Reads two device logs (raw `adb logcat` dumps) and emits e1_e2_recheck.csv
plus a short console summary. Read-only: never touches production code.
"""
import io
import json
import os
import re
import sys

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OLD_LOG = os.path.join(os.path.dirname(BASE), "source_p2_04", "probe_and_search.log")
NEW_LOG = os.path.join(BASE, "probe_rerun.log")
OUT_CSV = os.path.join(BASE, "e1_e2_recheck.csv")

PROBE_RE = re.compile(r"PROBE (\{.*\})\s*$")


def load(path):
    """Return {(site_key, stage): record} keeping the last record per pair."""
    data = {}
    order = []
    with io.open(path, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            m = PROBE_RE.search(line.rstrip())
            if not m:
                continue
            try:
                rec = json.loads(m.group(1))
            except ValueError:
                continue
            key = rec.get("site_key", "")
            stage = rec.get("stage", "")
            if key not in order:
                order.append(key)
            data[(key, stage)] = rec
    return data, order


def stage(rec, name):
    if not rec:
        return "NOT_RUN"
    r = rec.get(name)
    return r or "NOT_RUN"


def main():
    old, old_order = load(OLD_LOG)
    new, new_order = load(NEW_LOG)
    keys = [k for k in old_order if k in {kk for kk, _ in new}] or old_order
    # keep the old ordering, append any site only present in the new run
    for k in new_order:
        if k not in keys:
            keys.append(k)

    # E classification must match the P2-04 admission report: a site is in E
    # when it has no usable search (not A/B) and shows either a deterministic
    # exception or a probe-time timeout.  E1 = deterministic exception,
    # E2 = probe-time timeout only.
    rows = []
    for key in keys:
        name = ""
        for src in (old, new):
            for (k, s), rec in src.items():
                if k == key and rec.get("site_name"):
                    name = rec["site_name"]
                    break
            if name:
                break
        o_home, n_home = old.get((key, "home")), new.get((key, "home"))
        o_search, n_search = old.get((key, "search")), new.get((key, "search"))
        o_inst, n_inst = old.get((key, "instantiate")), new.get((key, "instantiate"))
        rows.append(
            {
                "key": key,
                "name": name,
                "old_instantiate": stage(o_inst, "status"),
                "old_home": stage(o_home, "status"),
                "old_home_note": stage(o_home, "note"),
                "old_search": stage(o_search, "status"),
                "old_search_note": stage(o_search, "note"),
                "old_exception": stage(o_home, "exception_type"),
                "new_instantiate": stage(n_inst, "status"),
                "new_home": stage(n_home, "status"),
                "new_home_ms": stage(n_home, "duration_ms"),
                "new_home_note": stage(n_home, "note"),
                "new_search": stage(n_search, "status"),
                "new_search_note": stage(n_search, "note"),
                "new_search_ms": stage(n_search, "duration_ms"),
                "new_exception": stage(n_home, "exception_type"),
            }
        )

    cols = [
        "key",
        "name",
        "old_instantiate",
        "old_home",
        "old_home_note",
        "old_search",
        "old_search_note",
        "old_exception",
        "new_instantiate",
        "new_home",
        "new_home_ms",
        "new_home_note",
        "new_search",
        "new_search_ms",
        "new_search_note",
        "new_exception",
    ]
    with io.open(OUT_CSV, "w", encoding="utf-8", newline="") as fh:
        fh.write(",".join(cols) + "\n")
        for r in rows:
            fh.write(",".join(json.dumps(str(r[c]) if r[c] != "" else "", ensure_ascii=False) for c in cols) + "\n")

    old_blocked = [r["key"] for r in rows if r["old_home"] == "BLOCKED"]
    recovered = [r["key"] for r in rows if r["old_home"] == "BLOCKED" and r["new_home"] in ("PASS", "PARTIAL")]
    still_blocked = [r["key"] for r in rows if r["old_home"] == "BLOCKED" and r["new_home"] == "BLOCKED"]
    changed_bad = [r["key"] for r in rows if r["new_home"] in ("FAIL", "BLOCKED") and r["old_home"] not in ("FAIL", "BLOCKED")]

    print("sites_old=%d sites_new=%d" % (len(old_order), len(new_order)))
    print("old_blocked=%d %s" % (len(old_blocked), ",".join(old_blocked)))
    print("recovered=%d %s" % (len(recovered), ",".join(recovered)))
    print("still_blocked=%d %s" % (len(still_blocked), ",".join(still_blocked)))
    print("newly_bad=%d %s" % (len(changed_bad), ",".join(changed_bad)))
    # Dm84 detail
    for r in rows:
        if r["key"] == "Dm84":
            print("Dm84 old_home=%s old_search=%s new_home=%s(%sms) new_search=%s(%sms)"
                  % (r["old_home"], r["old_search"], r["new_home"], r["new_home_ms"], r["new_search"], r["new_search_ms"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
