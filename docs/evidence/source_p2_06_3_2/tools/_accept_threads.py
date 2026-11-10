lines = open("debuggerd_backtrace.txt", encoding="utf-8", errors="replace").read().splitlines()
for i, l in enumerate(lines):
    if "ServerSocket.accept" in l:
        hdr = None
        for k in range(i, max(0, i-60), -1):
            if lines[k].startswith('"'):
                hdr = lines[k].strip(); break
        owner = next((lines[j].strip() for j in range(i, min(i+6, len(lines))) if ("catvod" in lines[j] or "NanoHttpd" in lines[j])), None)
        print(hdr, "=>", owner)
