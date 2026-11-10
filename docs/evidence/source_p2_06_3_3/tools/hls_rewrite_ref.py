"""P2-06-3-3 参考实现：HLS 清单 URI 重写（仅设计验证用，不进入生产代码）。

对应 Java 侧计划实现的 `HlsProxy.rewritePlaylist(...)`：
  - 输入：上游清单文本 + 重定向后的最终 URL + 本地代理端口 + 透传请求头
  - 输出：所有需要远程获取的 URI 都指向本地代理的清单文本

设计约束（与报告 §5 一致）：
  1. 相对 URI 一律以「重定向后的最终 URL」为基准解析为绝对地址；
  2. 已指向本地代理的 URI 不再二次包装（深度上限 1）；
  3. 只包装 http/https；其它协议原样保留并计数；
  4. 查询串与片段原样保留；
  5. 行尾风格（LF/CRLF）保持不变。
"""

from __future__ import annotations

import base64
import urllib.parse

PROXY_PATH = "/proxy"
LOOPBACK_HOSTS = {"127.0.0.1", "localhost", "::1"}

# 需要重写 URI 属性的标签（属性名统一大写比较）
# 属性 URI 指向「另一个清单」的标签
PLAYLIST_ATTR_TAGS = (
    "#EXT-X-MEDIA",
    "#EXT-X-I-FRAME-STREAM-INF",
    "#EXT-X-RENDITION-REPORT",
)

# 属性 URI 指向「媒体/密钥等二进制」的标签（必须走 do=segment，不能按 m3u8 处理）
MEDIA_ATTR_TAGS = (
    "#EXT-X-KEY",
    "#EXT-X-SESSION-KEY",
    "#EXT-X-MAP",
    "#EXT-X-PART",
    "#EXT-X-PRELOAD-HINT",
    "#EXT-X-SESSION-DATA",
)

URI_ATTR_TAGS = PLAYLIST_ATTR_TAGS + MEDIA_ATTR_TAGS


def encode_header_block(headers: dict[str, str]) -> str:
    """把要透传的请求头编码为 base64url（不含 padding），避免出现在日志里。"""
    lines = [f"{k}:{v}" for k, v in headers.items() if v]
    return base64.urlsafe_b64encode("\n".join(lines).encode("utf-8")).decode("ascii").rstrip("=")


def local_proxy_url(port: int, kind: str, target: str, headers: dict[str, str] | None = None) -> str:
    """生成本地代理 URL；port<=0 时抛错（对应「服务未监听不得生成 URL」）。"""
    if port <= 0:
        raise ValueError("proxy port not bound")
    if kind not in ("m3u8", "segment"):
        raise ValueError(f"unsupported proxy kind: {kind}")
    query = {"do": kind, "url": target}
    if headers:
        enc = encode_header_block(headers)
        if enc:
            query["h"] = enc
    return f"http://127.0.0.1:{port}{PROXY_PATH}?{urllib.parse.urlencode(query, quote_via=urllib.parse.quote, safe='')}"


def decode_target(raw: str) -> str:
    """解码上游 URL：**边解边停**，最多两次。

    关键教训（本目录测试第一条就抓到）：无脑解两次会把已解码 URL 里的 `%2F`
    也吃掉（`?hash=ab%2Fcd` → `ab/cd`），改变上游语义。正确做法是先看是否已经
    以 http(s):// 开头，是则原样返回；否则解一次再看，仍未成型才再解一次。
    """
    current = raw.strip()
    for _ in range(2):
        if current.startswith(("http://", "https://")):
            return current
        nxt = urllib.parse.unquote(current)
        if nxt == current:
            break
        current = nxt
    return current


def is_loopback_proxy(uri: str, port: int | None = None) -> bool:
    """判断 URI 是否已经指向本地代理（防嵌套）。"""
    try:
        parts = urllib.parse.urlsplit(uri)
    except ValueError:
        return False
    if parts.path != PROXY_PATH:
        return False
    if parts.hostname not in LOOPBACK_HOSTS:
        return False
    if port is None:
        return True
    try:
        return parts.port == port
    except ValueError:
        return False


def validate_target(uri: str, allow_private: bool = False) -> tuple[bool, str]:
    """上游 URL 安全校验：协议白名单 + 拒绝回环/私网（除非显式允许）。"""
    try:
        parts = urllib.parse.urlsplit(uri)
    except ValueError:
        return False, "unparsable"
    if parts.scheme not in ("http", "https"):
        return False, "scheme_not_allowed"
    host = parts.hostname or ""
    if not host:
        return False, "host_missing"
    if not allow_private and (host in LOOPBACK_HOSTS or host.startswith("127.")):
        return False, "loopback_target"
    if not allow_private and host in ("169.254.169.254", "metadata.google.internal"):
        return False, "metadata_target"
    return True, "ok"


def resolve_uri(base: str, uri: str) -> str:
    return urllib.parse.urljoin(base, uri.strip())


def _rewrite_uri_attr(line: str, base: str, port: int, headers: dict[str, str], kind: str) -> tuple[str, int]:
    """重写形如 `#EXT-X-KEY:METHOD=AES-128,URI="key.bin"` 的属性。"""
    out, count = [], 0
    i = 0
    upper = line.upper()
    while True:
        idx = upper.find('URI="', i)
        if idx < 0:
            out.append(line[i:])
            break
        start = idx + len('URI="')
        end = line.find('"', start)
        if end < 0:
            out.append(line[i:])
            break
        out.append(line[i:start])
        raw = line[start:end]
        absolute = resolve_uri(base, raw)
        ok, _ = validate_target(absolute, allow_private=True)
        if ok and not is_loopback_proxy(absolute):
            out.append(local_proxy_url(port, kind, absolute, headers))
            count += 1
        else:
            out.append(raw)
        i = end + 1
    return "".join(out), count


def rewrite_playlist(text: str, base: str, port: int, headers: dict[str, str] | None = None) -> tuple[str, dict[str, int]]:
    """重写清单；返回 (新文本, 统计)。"""
    headers = headers or {}
    stats = {"variant": 0, "segment": 0, "attr": 0, "skipped": 0, "proxied_passthrough": 0}
    if port <= 0:
        raise ValueError("proxy port not bound")

    newline = "\r\n" if "\r\n" in text else "\n"
    lines = text.split(newline)
    out: list[str] = []
    expect_variant_uri = False

    for line in lines:
        stripped = line.strip()

        if expect_variant_uri and stripped and not stripped.startswith("#"):
            absolute = resolve_uri(base, stripped)
            ok, _ = validate_target(absolute, allow_private=True)
            if ok and not is_loopback_proxy(absolute):
                out.append(local_proxy_url(port, "m3u8", absolute, headers))
                stats["variant"] += 1
            else:
                out.append(line)
                stats["skipped"] += 1
            expect_variant_uri = False
            continue

        if stripped.startswith("#EXT-X-STREAM-INF"):
            expect_variant_uri = True
            out.append(line)
            continue

        upper_line = stripped.upper()
        if any(upper_line.startswith(tag) for tag in URI_ATTR_TAGS):
            kind = "m3u8" if any(upper_line.startswith(tag) for tag in PLAYLIST_ATTR_TAGS) else "segment"
            rewritten, count = _rewrite_uri_attr(line, base, port, headers, kind)
            out.append(rewritten)
            stats["attr"] += count
            continue

        if stripped and not stripped.startswith("#"):
            absolute = resolve_uri(base, stripped)
            ok, _ = validate_target(absolute, allow_private=True)
            if ok:
                if is_loopback_proxy(absolute):
                    out.append(line)
                    stats["proxied_passthrough"] += 1
                else:
                    out.append(local_proxy_url(port, "segment", absolute, headers))
                    stats["segment"] += 1
            else:
                out.append(line)
                stats["skipped"] += 1
            continue

        out.append(line)

    return newline.join(out), stats


# --- 能力注册与 URL 生成契约（对应报告 §7）------------------------------------
# 首期只注册 hls_proxy / segment_proxy；jar/drive 显式未注册。
CAPABILITIES = {
    "direct": True,         # 不需要代理，直接播放
    "hls_proxy": True,      # do=m3u8（清单）
    "segment_proxy": True,  # do=segment（媒体/密钥）
    "jar_proxy": False,     # do=jar：本阶段不接管
    "drive_proxy": False,   # do=drive：本阶段不接管
}


def capability_url(port: int, capability: str, target: str, headers: dict[str, str] | None = None) -> str:
    """按能力注册表生成 URL；未注册或端口未绑定一律抛错，绝不返回无效 localhost URL。"""
    if capability not in CAPABILITIES:
        raise ValueError(f"unknown capability: {capability}")
    if not CAPABILITIES[capability]:
        raise ValueError(f"capability not registered: {capability}")
    if capability == "direct":
        return target
    if port <= 0:
        raise ValueError("proxy port not bound")
    kind = "m3u8" if capability == "hls_proxy" else "segment"
    return local_proxy_url(port, kind, target, headers)
