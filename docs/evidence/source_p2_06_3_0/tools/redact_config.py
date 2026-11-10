# -*- coding: utf-8 -*-
"""SOURCE-P2-06-3-0: 生成脱敏配置（ext 只留长度，不落原文）。

输出: docs/evidence/source_p2_06_3_0/sub_config_redacted.json
"""
import io
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
EVID = os.path.dirname(HERE)


def main():
    cfg = json.load(io.open(os.path.join(EVID, "sub_config_raw.json"), "r", encoding="utf-8"))
    for s in cfg.get("sites") or []:
        ext = s.get("ext")
        if ext is None:
            continue
        text = json.dumps(ext, ensure_ascii=False) if isinstance(ext, (dict, list)) else str(ext)
        s["ext"] = "<redacted:%d>" % len(text)
    io.open(os.path.join(EVID, "sub_config_redacted.json"), "w", encoding="utf-8").write(
        json.dumps(cfg, ensure_ascii=False, indent=1))
    print("redacted sites=%d" % len(cfg.get("sites") or []))


if __name__ == "__main__":
    main()
