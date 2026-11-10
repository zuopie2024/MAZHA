# -*- coding: utf-8 -*-
"""SOURCE-P2-06-3-0: 拉取订阅 + 解尾包 base64 + 跳过 // 注释行（只读）。

用法:
  python docs/evidence/source_p2_06_3_0/tools/decode_subscription.py

输出:
  docs/evidence/source_p2_06_3_0/sub_raw.bin          # 原始 JPEG
  docs/evidence/source_p2_06_3_0/sub_config_raw.json  # 48 站 JSON
"""
import base64
import io
import json
import os
import re
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
EVID = os.path.dirname(HERE)
URL = "http://www.xn--sss604efuw.cc/tv"
MARKER = "ew0KInNwaWRlciI6"  # base64("{\r\n\"spider\":")


def main():
    req = urllib.request.Request(URL, headers={"User-Agent": "okhttp/3.12.0"})
    raw = urllib.request.urlopen(req, timeout=30).read()
    io.open(os.path.join(EVID, "sub_raw.bin"), "wb").write(raw)
    eoi = raw.rfind(b"\xff\xd9")
    blob = raw[eoi + 2:].decode("utf-8", "ignore")
    clean = re.sub(r"[^A-Za-z0-9+/=]", "", blob)
    idx = clean.find(MARKER)
    if idx < 0:
        raise SystemExit("base64 marker not found")
    cand = clean[idx:]
    cand = cand[:(len(cand) // 4) * 4]
    data = base64.b64decode(cand).decode("utf-8")
    # 订阅里混有 JS 注释行（如 //{"key":"原创",…}），逐行跳过而不是直接 json.loads。
    kept = [ln for ln in data.splitlines() if not ln.lstrip().startswith("//")]
    cfg = json.loads("\n".join(kept))
    io.open(os.path.join(EVID, "sub_config_raw.json"), "w", encoding="utf-8").write(
        json.dumps(cfg, ensure_ascii=False, indent=1))
    print("bytes=%d sites=%d lives=%d parses=%d" % (
        len(raw), len(cfg.get("sites") or []), len(cfg.get("lives") or []), len(cfg.get("parses") or [])))


if __name__ == "__main__":
    main()
