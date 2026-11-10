import sys, io
sys.path.insert(0, "tools")
from hls_rewrite_ref import rewrite_playlist

PORT = 49321
cases = [
    ("sj_master.m3u8", "https://vip.ffzy-plays.com/20261003/59027_0107d843/index.m3u8", "sj_master.rewritten.m3u8"),
    ("gy_master.m3u8", "https://v14.wsyzym3u8.com/202610/18/Tdg7dHu7SM27/video/index.m3u8", "gy_master.rewritten.m3u8"),
    ("sj_sub.m3u8", "https://vip.ffzy-plays.com/20261003/59027_0107d843/3000k/hls/mixed.m3u8", "sj_sub.rewritten.m3u8"),
]
report = []
for src, base, dst in cases:
    text = open(src, encoding="utf-8", errors="replace").read()
    out, stats = rewrite_playlist(text, base, PORT)
    open(dst, "w", encoding="utf-8", newline="").write(out)
    report.append(f"## {src} ({len(text)} chars) base={base}")
    report.append(f"   stats={stats}")
    report.append(f"   first_rewritten_line={next((l for l in out.splitlines() if 'do=' in l), '')[:200]}")
    report.append("")
open("rewrite_demo.txt", "w", encoding="utf-8").write("\n".join(report))
print("\n".join(report))
