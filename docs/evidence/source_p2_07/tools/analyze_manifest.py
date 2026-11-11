# -*- coding: utf-8 -*-
"""SOURCE-P2-07: classify one HLS playlist text into an evidence row.

Usage: python analyze_manifest.py <playlist-file> [--kind master|media]
Prints JSON with tag presence and counts; never prints full URLs (host+path only).
"""
import collections
import json
import os
import re
import sys
from urllib.parse import urlsplit

TAGS = [
    "#EXT-X-STREAM-INF",
    "#EXT-X-MEDIA",
    "#EXT-X-I-FRAME-STREAM-INF",
    "#EXT-X-MAP",
    "#EXT-X-KEY",
    "#EXT-X-SESSION-KEY",
    "#EXT-X-BYTERANGE",
    "#EXT-X-PART",
    "#EXT-X-PRELOAD-HINT",
    "#EXT-X-RENDITION-REPORT",
    "#EXT-X-TARGETDURATION",
    "#EXT-X-ENDLIST",
    "#EXT-X-PLAYLIST-TYPE",
    "#EXT-X-MEDIA-SEQUENCE",
    "#EXT-X-SKIP",
    "#EXT-X-DATERANGE",
]


def redact(url: str) -> str:
    try:
        p = urlsplit(url)
        path = p.path
        ext = os.path.splitext(path)[1]
        return "%s://%s%s" % (p.scheme, p.netloc, path[:0] + ("…" + ext if ext else ""))
    except Exception:
        return "<unparsed>"


def main() -> None:
    path = sys.argv[1]
    text = open(path, "r", encoding="utf-8", errors="replace").read()
    lines = [l.strip() for l in text.splitlines() if l.strip()]
    counts = collections.Counter()
    known = {t: t for t in TAGS}
    for l in lines:
        if not l.startswith("#EXT"):
            continue
        name = l.split(":", 1)[0].strip()
        if name in known:
            counts[name] += 1
    uris = [l for l in lines if not l.startswith("#")]
    ext_hist = collections.Counter()
    schemes = collections.Counter()
    for u in uris:
        try:
            p = urlsplit(u)
            schemes[p.scheme] += 1
            ext_hist[os.path.splitext(p.path)[1].lower() or "<none>"] += 1
        except Exception:
            ext_hist["<unparsed>"] += 1
    key_methods = sorted(set(re.findall(r'METHOD=([A-Z0-9-]+)', text)))
    map_uris = re.findall(r'#EXT-X-MAP:URI="([^"]+)"', text)
    result = {
        "file": os.path.basename(path),
        "lines": len(lines),
        "uris": len(uris),
        "kind": "master" if counts["#EXT-X-STREAM-INF"] else "media",
        "tags": {t: counts[t] for t in TAGS if counts[t]},
        "key_methods": key_methods,
        "ext_hist": dict(ext_hist),
        "schemes": dict(schemes),
        "map_count": len(map_uris),
        "first_uri_redacted": redact(uris[0]) if uris else "",
    }
    print(json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    main()
