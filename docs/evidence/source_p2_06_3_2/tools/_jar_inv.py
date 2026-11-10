import zipfile, os, hashlib
base = os.getcwd()
rows = []
for f in ["spider_dev.jar", "fallback_spider.jar", "gao_device.jar"]:
    p = os.path.join(base, f)
    z = zipfile.ZipFile(p)
    names = z.namelist()
    dex = z.read("classes.dex") if "classes.dex" in names else b""
    rows.append(f"## {f}  size={os.path.getsize(p)} sha256={hashlib.sha256(open(p,'rb').read()).hexdigest()[:16]}..")
    rows.append(f"   entries={names}")
    rows.append(f"   dex_bytes={len(dex)}")
    for pat, label in [(b"Lcom/github/catvod/spider/merge/Wl;", "merge/Wl"),
                       (b"Lcom/github/catvod/spider/merge/", "merge/*"),
                       (b"spider/mergeguard", "mergeguard/*"),
                       (b"NanoHttpd", "NanoHttpd"),
                       (b"/proxy", "/proxy"),
                       (b"do=ck", "do=ck"),
                       (b"do=jar", "do=jar"),
                       (b"do=m3u8", "do=m3u8"),
                       (b"6678", "6678"), (b"9978", "9978"), (b"10001", "10001")]:
        rows.append(f"   {label}: {dex.count(pat)}")
    rows.append("")
open("jar_inventory.txt","w",encoding="utf-8").write("\n".join(rows))
print("\n".join(rows))
