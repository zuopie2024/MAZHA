#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""最小 WebDAV 服务：只为验证 MAZHA 的 D1 同步链路（D 阶段批次 C）。

支持 PROPFIND / MKCOL / PUT / GET / HEAD / DELETE，Basic 认证，
PUT 支持 If-Match（不匹配回 412），并把每条请求写进日志文件。
不用第三方库，Windows 上直接 python 跑。
"""
import base64
import hashlib
import os
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "davroot")
LOG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "dav_requests.log")
USER = "mazha"
PASSWORD = "mazha-test-1234"
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 18080

_lock = threading.Lock()


def log(line):
    with _lock:
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(line + "\n")
    print(line, flush=True)


def etag_of(path):
    h = hashlib.sha1()
    with open(path, "rb") as f:
        h.update(f.read())
    return '"%s"' % h.hexdigest()[:16]


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "MazhaDavTest/1.0"

    def log_message(self, fmt, *args):  # 静音默认日志
        pass

    # ---------- 工具 ----------
    def _auth_ok(self):
        raw = self.headers.get("Authorization", "")
        if not raw.startswith("Basic "):
            return False
        try:
            decoded = base64.b64decode(raw[6:]).decode("utf-8")
        except Exception:
            return False
        return decoded == "%s:%s" % (USER, PASSWORD)

    def _need_auth(self):
        log("REQ %s %s -> 401" % (self.command, self.path))
        body = b"auth required"
        self.send_response(401)
        self.send_header("WWW-Authenticate", 'Basic realm="mazha-dav"')
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _fs(self):
        rel = unquote(self.path.split("?")[0]).lstrip("/")
        rel = rel[len("dav/"):] if rel.startswith("dav/") else rel
        full = os.path.normpath(os.path.join(ROOT, rel))
        if not full.startswith(os.path.normpath(ROOT)):
            return None
        return full

    def _read_body(self):
        length = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(length) if length else b""

    # ---------- 方法 ----------
    def do_PROPFIND(self):
        if not self._auth_ok():
            return self._need_auth()
        self._read_body()
        fs = self._fs()
        if fs is None:
            self.send_error(400)
            return
        if not os.path.exists(fs):
            log("REQ PROPFIND %s -> 404" % self.path)
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        entries = []
        if os.path.isdir(fs):
            names = sorted(os.listdir(fs))
            href_base = self.path.split("?")[0].rstrip("/") + "/"
            entries.append((href_base, os.path.isdir(fs), 0, ""))
            for name in names:
                p = os.path.join(fs, name)
                if os.path.isfile(p):
                    entries.append((href_base + name, False, os.path.getsize(p), etag_of(p)))
        else:
            reported = etag_of(fs)
            if os.path.exists(os.path.join(ROOT, "stale.flag")):
                reported = '"stale-etag"'  # 故意报旧 etag，用来验证客户端 If-Match → 412 冲突路径
            entries.append((self.path.split("?")[0], False, os.path.getsize(fs), reported))
        parts = ['<?xml version="1.0" encoding="utf-8"?>', '<d:multistatus xmlns:d="DAV:">']
        for href, isdir, size, etag in entries:
            parts.append("<d:response><d:href>%s</d:href><d:propstat><d:prop>" % href)
            if isdir:
                parts.append("<d:resourcetype><d:collection/></d:resourcetype>")
            else:
                parts.append("<d:resourcetype/>")
                parts.append("<d:getcontentlength>%d</d:getcontentlength>" % size)
                parts.append("<d:getetag>%s</d:getetag>" % etag)
            parts.append("</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>")
        parts.append("</d:multistatus>")
        body = "".join(parts).encode("utf-8")
        log("REQ PROPFIND %s -> 207 (%d entries)" % (self.path, len(entries)))
        self.send_response(207)
        self.send_header("Content-Type", "application/xml; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_MKCOL(self):
        if not self._auth_ok():
            return self._need_auth()
        self._read_body()
        fs = self._fs()
        if fs is None:
            self.send_error(400)
            return
        if os.path.isdir(fs):
            status = 405
        else:
            os.makedirs(fs, exist_ok=True)
            status = 201
        log("REQ MKCOL %s -> %d" % (self.path, status))
        self.send_response(status)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_PUT(self):
        if not self._auth_ok():
            return self._need_auth()
        data = self._read_body()
        fs = self._fs()
        if fs is None:
            self.send_error(400)
            return
        if_match = self.headers.get("If-Match")
        if if_match and os.path.isfile(fs):
            current = etag_of(fs)
            if if_match.strip() != current:
                log("REQ PUT %s if-match=%s actual=%s -> 412" % (self.path, if_match, current))
                self.send_response(412)
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
        os.makedirs(os.path.dirname(fs), exist_ok=True)
        with open(fs, "wb") as f:
            f.write(data)
        log("REQ PUT %s bytes=%d etag=%s if-match=%s -> 201"
            % (self.path, len(data), etag_of(fs), if_match or "-"))
        self.send_response(201)
        self.send_header("ETag", etag_of(fs))
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        if not self._auth_ok():
            return self._need_auth()
        fs = self._fs()
        if fs is None or not os.path.isfile(fs):
            log("REQ GET %s -> 404" % self.path)
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        with open(fs, "rb") as f:
            data = f.read()
        log("REQ GET %s bytes=%d etag=%s -> 200" % (self.path, len(data), etag_of(fs)))
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("ETag", etag_of(fs))
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_HEAD(self):
        if not self._auth_ok():
            return self._need_auth()
        fs = self._fs()
        if fs is None or not os.path.isfile(fs):
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("ETag", etag_of(fs))
        self.send_header("Content-Length", str(os.path.getsize(fs)))
        self.end_headers()


if __name__ == "__main__":
    os.makedirs(ROOT, exist_ok=True)
    with open(LOG, "w", encoding="utf-8") as f:
        f.write("# mazha webdav test server log (port %d)\n" % PORT)
    print("listening on 127.0.0.1:%d root=%s user=%s" % (PORT, ROOT, USER), flush=True)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()

