# -*- coding: utf-8 -*-
"""SOURCE-P2-07: decode the CURRENT subscription blob captured to sub_raw.bin.

Input : docs/evidence/source_p2_07/sub_raw.bin   (JPEG-wrapped, base64 tail)
Output: docs/evidence/source_p2_07/sub_config.json
        docs/evidence/source_p2_07/sub_config_redacted.json   (ext/api secrets masked)
        docs/evidence/source_p2_07/sub_sites.csv              (one row per site)
        docs/evidence/source_p2_07/sub_decode_summary.txt

Rules (same as P2-06-3-0):
  * locate last JPEG EOI (FF D9), take the remainder as text
  * strip every non-base64 char, start at marker base64('{\r\n"spider":')
  * decode, then DROP lines whose stripped form starts with '//'
  * parse JSON; never print secrets
"""
import base64
import csv
import io
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
EVID = os.path.dirname(HERE)
MARKER = "ew0KInNwaWRlciI6"


def decode(raw: bytes) -> tuple[str, dict]:
    eoi = raw.rfind(b"\xff\xd9")
    if eoi < 0:
        raise SystemExit("no JPEG EOI found")
    blob = raw[eoi + 2:].decode("utf-8", "ignore")
    clean = re.sub(r"[^A-Za-z0-9+/=]", "", blob)
    idx = clean.find(MARKER)
    if idx < 0:
        raise SystemExit("base64 marker not found")
    body = clean[idx:]
    body = body[: len(body) - (len(body) % 4)]
    text = base64.b64decode(body + "==", validate=False).decode("utf-8", "ignore")
    kept, dropped = [], 0
    for line in text.splitlines():
        if line.strip().startswith("//"):
            dropped += 1
            continue
        kept.append(line)
    return text, json.loads("\n".join(kept)), dropped


def mask(value: str, keep: int = 0) -> str:
    if not value:
        return ""
    return "<redacted:%d>" % len(value)


def main() -> None:
    raw = io.open(os.path.join(EVID, "sub_raw.bin"), "rb").read()
    text, cfg, dropped = decode(raw)
    io.open(os.path.join(EVID, "_decoded.txt"), "w", encoding="utf-8", newline="\n").write(text)
    io.open(os.path.join(EVID, "sub_config_raw.json"), "w", encoding="utf-8", newline="\n").write(
        json.dumps(cfg, ensure_ascii=False, indent=1)
    )

    sites = cfg.get("sites", [])
    lives = cfg.get("lives", [])
    parses = cfg.get("parses", [])

    red = json.loads(json.dumps(cfg))
    for s in red.get("sites", []):
        for key in ("ext", "jar", "api"):
            if isinstance(s.get(key), str) and len(s[key]) > 40:
                s[key] = mask(s[key])
    for p in red.get("parses", []):
        if isinstance(p.get("ext"), str):
            p["ext"] = mask(p["ext"])
    io.open(os.path.join(EVID, "sub_config_redacted.json"), "w", encoding="utf-8", newline="\n").write(
        json.dumps(red, ensure_ascii=False, indent=1)
    )

    rows = []
    for s in sites:
        rows.append(
            {
                "site_key": s.get("key", ""),
                "name": s.get("name", ""),
                "type": s.get("type", ""),
                "api": s.get("api", ""),
                "searchable": s.get("searchable", ""),
                "quick_search": s.get("quickSearch", ""),
                "filterable": s.get("filterable", ""),
                "player_type": s.get("playerType", ""),
                "has_ext": int(bool(s.get("ext"))),
                "ext_len": len(s.get("ext") or ""),
                "jar": s.get("jar", "") or "",
            }
        )
    with io.open(os.path.join(EVID, "sub_sites.csv"), "w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(rows[0].keys()) if rows else ["site_key"])
        w.writeheader()
        w.writerows(rows)

    api_hist = {}
    for r in rows:
        api_hist[r["api"]] = api_hist.get(r["api"], 0) + 1
    shared = {k: v for k, v in api_hist.items() if v > 1}

    summary = [
        "source=sub_raw.bin bytes=%d" % len(raw),
        "decoded_chars=%d dropped_comment_lines=%d" % (len(text), dropped),
        "sites=%d lives=%d parses=%d" % (len(sites), len(lives), len(parses)),
        "spider=%s" % cfg.get("spider", ""),
        "searchable=1 count=%d" % sum(1 for r in rows if str(r["searchable"]) == "1"),
        "quick_search=1 count=%d" % sum(1 for r in rows if str(r["quick_search"]) == "1"),
        "filterable=1 count=%d" % sum(1 for r in rows if str(r["filterable"]) == "1"),
        "has_ext=%d" % sum(r["has_ext"] for r in rows),
        "distinct_api=%d shared_api=%d" % (len(api_hist), len(shared)),
    ]
    for api, n in sorted(shared.items(), key=lambda kv: -kv[1]):
        summary.append("  shared api=%s sites=%d" % (api, n))
    with io.open(os.path.join(EVID, "sub_decode_summary.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(summary) + "\n")
    print("\n".join(summary))


if __name__ == "__main__":
    main()
