# -*- coding: utf-8 -*-
"""SOURCE-P2-07: join config + probe + hands-on evidence into the final 48-site matrix.

Inputs : sub_sites.csv, probe_sites.csv, EVIDENCE (below)
Output : site_hls_matrix.csv, site_hls_stats.txt
"""
import csv
import io
import os

HERE = os.path.dirname(os.path.abspath(__file__))
EVID = os.path.dirname(HERE)

# Hands-on evidence collected 2026-11-11 on APK 6CA5FEDF… (S1 build).
# level: E0..E4 ; form: what the *resource* actually is
EVIDENCE = {
    "视界": dict(
        level="E4",
        form="HLS/TS",
        container="MPEG-TS",
        encryption="none",
        manifest="master(97B,1 variant 800kbps 1920x1080) + media(27002B,496 TS)",
        uri_style="relative",
        cross_host="no",
        range="206 supported (Content-Range bytes 0-1023/851452)",
        play_evidence="device: PLAYER init ok 1920x1080, 5min+ continuous, seek ok",
        note="ffzy CDN; master→variant→TS through app proxy",
    ),
    "光影": dict(
        level="E3",
        form="HLS/TS",
        container="MPEG-TS",
        encryption="none",
        manifest="media playlist (560196B, 3374 TS, 2s)",
        uri_style="absolute",
        cross_host="yes (v14.wsyzym3u8.com → v14.wsyzyts.vip, ?sign=)",
        range="206 supported (Content-Range bytes 0-1023/420556)",
        play_evidence="E2/E3 by direct fetch of the URL captured earlier the same day; E4 not re-confirmed on this build",
        note="single media playlist, no master; signed segment URLs",
    ),
    "玩偶": dict(
        level="E4",
        form="HLS/TS (+cloud-drive dependency)",
        container="MPEG-TS",
        encryption="none",
        manifest="TS segments streamed via proxy 328KB–2.1MB (ct=video/mp2t)",
        uri_style="unknown (not observable in release build)",
        cross_host="unknown",
        range="not measured",
        play_evidence="device: PLAYER init ok, continuous playback; another title failed with Source error (drive/auth dependent)",
        note="flag=own; may resolve to quark drive for some titles",
    ),
    "海绵": dict(
        level="E4",
        form="cloud-drive direct (not HLS via proxy)",
        container="unknown (4K, 32:59)",
        encryption="n/a",
        manifest="no manifest fetched; url.len=0 → player resolved drive URL",
        uri_style="n/a",
        cross_host="n/a",
        range="n/a",
        play_evidence="device: PLAYER init ok 3840x2160, host=dl-c-zb-u.drive.quark.cn",
        note="depends on quark authorization state",
    ),
    "Dm84": dict(
        level="E4",
        form="MP4 direct (progressive)",
        container="MP4",
        encryption="n/a",
        manifest="none (not HLS)",
        uri_style="absolute https",
        cross_host="no",
        range="206 supported",
        play_evidence="device: PLAY probe 206 video/mp4 → PLAYER init ok 1920x1080 23:49",
        note="baseline for non-HLS path",
    ),
}


def main() -> dict:
    cfg = {r["site_key"]: r for r in csv.DictReader(io.open(os.path.join(EVID, "sub_sites.csv"), encoding="utf-8"))}
    probe = {r["site_key"]: r for r in csv.DictReader(io.open(os.path.join(EVID, "probe_sites.csv"), encoding="utf-8"))}
    rows = []
    for key, c in cfg.items():
        p = probe.get(key, {})
        e = EVIDENCE.get(key, {})
        rows.append(
            {
                "site_key": key,
                "name": c["name"],
                "type": c["type"],
                "api": c["api"],
                "searchable": c["searchable"],
                "quick_search": c["quick_search"],
                "has_ext": c["has_ext"],
                "probe_home": p.get("home", ""),
                "probe_search": p.get("search", ""),
                "probe_detail": p.get("detail", ""),
                "probe_player": p.get("player", ""),
                "probe_player_note": (p.get("player_note", "") or "")[:40],
                "evidence_level": e.get("level", "E0"),
                "resource_form": e.get("form", "未取得"),
                "container": e.get("container", ""),
                "encryption": e.get("encryption", ""),
                "manifest": e.get("manifest", ""),
                "uri_style": e.get("uri_style", ""),
                "cross_host": e.get("cross_host", ""),
                "range": e.get("range", ""),
                "play_evidence": e.get("play_evidence", ""),
                "note": e.get("note", ""),
            }
        )
    with io.open(os.path.join(EVID, "site_hls_matrix.csv"), "w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)

    import collections

    lvl = collections.Counter(r["evidence_level"] for r in rows)
    form = collections.Counter(r["resource_form"] for r in rows)
    stats = [
        "total_sites=%d" % len(rows),
        "probe_attempted=%d" % sum(1 for r in rows if r["probe_home"] not in ("", "MISSING")),
        "probe_player_url_returned=%d" % sum(1 for r in rows if "PLAY_URL_RETURNED=true" in r["probe_player_note"]),
        "evidence_levels=%s" % dict(sorted(lvl.items())),
        "resource_forms=%s" % dict(sorted(form.items(), key=lambda kv: -kv[1])),
    ]
    io.open(os.path.join(EVID, "site_hls_stats.txt"), "w", encoding="utf-8", newline="\n").write("\n".join(stats) + "\n")
    print("\n".join(stats))
    return {"rows": rows, "stats": stats}


if __name__ == "__main__":
    main()
