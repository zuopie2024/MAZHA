"""Slow / fast TMDB stand-in for the P6 "weak network" cell.

Purpose: give the app a root domain it can point at (custom mode) whose
responses can be slowed down on demand, so we can measure what MAZHA does
with a hanging upstream: receive-timeout classification, retry count and
whether the cache still shields the UI.

Endpoints
  GET /ctl?ms=20000   set the artificial delay for /3/* responses
  GET /3/<anything>   sleep(delay) then 200 {"page":1,"results":[],"total_pages":1}
  GET /t/p/<anything> 1x1 PNG, no delay (image channel stays healthy)

Every request is printed with a timestamp so the log next to the app's own
logcat/diag file can be lined up.
"""

from __future__ import annotations

import base64
import re
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PNG_1PX = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg=="
)

DELAY_MS = 0
OK_KEY = ''
DETAIL_IDS = re.compile(r'^/3/(?:movie|tv)/\d+$')
INVALID_KEY_BODY = b'{"status_code":7,"status_message":"Invalid API key"}'
HITS: dict[str, int] = {}

DISCOVER_BODY = (
    b'{"page":1,"total_results":1,"total_pages":1,"results":[{'
    b'"id":870028,"media_type":"movie","title":"Fixture Movie","name":"Fixture Movie",'
    b'"original_title":"Fixture Movie","original_name":"Fixture Movie",'
    b'"release_date":"2026-01-01","first_air_date":"2026-01-01",'
    b'"vote_average":7.0,"vote_count":10,"popularity":5.0,'
    b'"overview":"fixture","poster_path":null,"backdrop_path":null,'
    b'"genre_ids":[28],"adult":false,"original_language":"en"}]}'
)

SEARCH_BODY = (
    b'{"page":1,"total_results":1,"total_pages":1,"results":[{'
    b'"id":603,"media_type":"movie","title":"The Matrix","name":"The Matrix",'
    b'"original_title":"The Matrix","original_name":"The Matrix",'
    b'"release_date":"1999-03-31","first_air_date":"1999-03-31",'
    b'"vote_average":8.2,"vote_count":25000,"popularity":88.0,'
    b'"overview":"A hacker learns the truth.","poster_path":null,"backdrop_path":null,'
    b'"genre_ids":[28,878],"adult":false,"original_language":"en"}]}'
)


DETAIL_BODY = (
    b'{"id":603,"title":"The Matrix","original_title":"The Matrix",'
    b'"release_date":"1999-03-31","vote_average":8.2,"vote_count":25000,'
    b'"overview":"A hacker learns the truth.","tagline":"","runtime":136,'
    b'"status":"Released","poster_path":null,"backdrop_path":null,'
    b'"genres":[{"id":28,"name":"Action"}],"production_companies":[],'
    b'"credits":{"cast":[],"crew":[]},"images":{"backdrops":[],"posters":[]},'
    b'"videos":{"results":[]},"recommendations":{"page":1,"results":[],"total_pages":0,"total_results":0}}'
)


def log(message: str) -> None:
    print(f"{time.strftime('%H:%M:%S')} {message}", flush=True)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt: str, *args) -> None:  # silence default logging
        return

    def _send(self, status: int, body: bytes, ctype: str) -> None:
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:  # noqa: N802
        global DELAY_MS
        parsed = urlparse(self.path)
        path = parsed.path
        started = time.time()

        if path == "/ctl":
            query = parse_qs(parsed.query)
            DELAY_MS = int((query.get("ms") or ["0"])[0])
            body = f"delay_ms={DELAY_MS}".encode()
            log(f"CTL delay_ms={DELAY_MS}")
            self._send(200, body, "text/plain; charset=utf-8")
            return

        if path == "/ctl/stats":
            body = "\n".join(f"{k}\t{v}" for k, v in sorted(HITS.items())).encode()
            self._send(200, body or b"(none)", "text/plain; charset=utf-8")
            return

        if path == "/ctl/reset":
            HITS.clear()
            self._send(200, b"reset", "text/plain; charset=utf-8")
            return

        if path == "/ctl/auth":
            global OK_KEY
            # 只认某一个 api_key，其余一律 401（模拟「自定义凭据失效」，
            # 用来验证 TmdbClient 的 _fallback 是否会换凭据重打一次）。
            query = parse_qs(parsed.query)
            OK_KEY = (query.get("ok_key") or [""])[0]
            body = f"ok_key={OK_KEY or '(accept all)'}".encode()
            log(f"CTL ok_key={OK_KEY or '(accept all)'}")
            self._send(200, body, "text/plain; charset=utf-8")
            return

        if path.startswith("/t/p/"):
            log(f"IMG {path} -> 200 png")
            self._send(200, PNG_1PX, "image/png")
            return

        if path.startswith("/3/"):
            HITS[path] = HITS.get(path, 0) + 1
            if DELAY_MS:
                time.sleep(DELAY_MS / 1000.0)
            key = (parse_qs(parsed.query).get("api_key") or [""])[0]
            if not key:
                auth = self.headers.get("Authorization") or ""
                if auth.lower().startswith("bearer "):
                    key = auth[7:].strip()
            if OK_KEY and key != OK_KEY:
                elapsed = int((time.time() - started) * 1000)
                log(f"API {self.path} delay={DELAY_MS}ms served_after={elapsed}ms -> 401 key={key!r}")
                try:
                    self._send(401, INVALID_KEY_BODY, "application/json")
                except (BrokenPipeError, ConnectionResetError):
                    pass
                return
            if path.startswith("/3/search/"):
                body = SEARCH_BODY
            elif path.startswith("/3/discover/"):
                body = DISCOVER_BODY
            elif DETAIL_IDS.match(path):
                body = DETAIL_BODY
            else:
                body = b'{"page":1,"results":[],"total_pages":1}'
            elapsed = int((time.time() - started) * 1000)
            log(f"API {path} delay={DELAY_MS}ms served_after={elapsed}ms -> 200 key={key!r}")
            try:
                self._send(200, body, "application/json")
            except (BrokenPipeError, ConnectionResetError):
                log(f"API {path} client_gone_after={elapsed}ms")
            return

        log(f"MISS {path} -> 404")
        self._send(404, b"not found", "text/plain")


def main() -> None:
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8899
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    log(f"listening on 127.0.0.1:{port} (delay=0)")
    server.serve_forever()


if __name__ == "__main__":
    main()
