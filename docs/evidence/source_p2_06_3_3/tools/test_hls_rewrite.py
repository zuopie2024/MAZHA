"""P2-06-3-3 设计验证测试：HLS URI 重写规则（参考实现，非生产代码）。

运行：`python tools/test_hls_rewrite.py -v`
覆盖报告 §5 的 18 条规则与 §8 的安全边界（SSRF/协议白名单/端口未绑定）。
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))

from hls_rewrite_ref import (  # noqa: E402
    CAPABILITIES,
    capability_url,
    decode_target,
    is_loopback_proxy,
    local_proxy_url,
    resolve_uri,
    rewrite_playlist,
    validate_target,
)

PORT = 49321
BASE = "https://vip.ffzy-plays.com/20261003/59027_0107d843/index.m3u8"


def rewritten_uris(text: str) -> list[str]:
    import re

    return re.findall(r"url=([^&\s]+)", text)


class PortAndUrlContract(unittest.TestCase):
    def test_port_not_bound_must_raise(self):
        with self.assertRaises(ValueError):
            local_proxy_url(0, "m3u8", BASE)
        with self.assertRaises(ValueError):
            local_proxy_url(-1, "segment", BASE)

    def test_unknown_kind_rejected(self):
        with self.assertRaises(ValueError):
            local_proxy_url(PORT, "jar", BASE)

    def test_url_carries_kind_and_encoded_target(self):
        url = local_proxy_url(PORT, "m3u8", BASE, {"User-Agent": "okhttp/4"})
        self.assertTrue(url.startswith(f"http://127.0.0.1:{PORT}/proxy?do=m3u8&url="))
        self.assertIn("&h=", url)
        self.assertNotIn("https://vip", url)  # 目标必须编码，避免二次解析


class DecodeRules(unittest.TestCase):
    def test_single_and_double_encoded(self):
        target = "https://a.example/x/index.m3u8?k=1&t=2"
        once = "https%3A%2F%2Fa.example%2Fx%2Findex.m3u8%3Fk%3D1%26t%3D2"
        twice = once.replace("%", "%25")
        self.assertEqual(decode_target(once), target)
        self.assertEqual(decode_target(twice), target)

    def test_decode_is_idempotent_for_plain_url(self):
        self.assertEqual(decode_target(BASE), BASE)

    def test_decode_does_not_break_query_with_percent(self):
        target = "https://a.example/seg.ts?hash=ab%2Fcd"
        self.assertEqual(decode_target(target), target)


class MasterPlaylist(unittest.TestCase):
    def test_relative_variant_resolved_against_base(self):
        text = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=800000\n3000k/hls/mixed.m3u8\n"
        out, stats = rewrite_playlist(text, BASE, PORT)
        self.assertEqual(stats["variant"], 1)
        self.assertIn("do=m3u8", out)
        self.assertIn("3000k%2Fhls%2Fmixed.m3u8", out)

    def test_absolute_variant_kept_absolute(self):
        text = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nhttps://cdn.example/v/index.m3u8\n"
        out, stats = rewrite_playlist(text, BASE, PORT)
        self.assertEqual(stats["variant"], 1)
        self.assertIn("cdn.example", out)


class MediaPlaylist(unittest.TestCase):
    def test_relative_segment_uses_segment_kind(self):
        text = "#EXTM3U\n#EXTINF:6.0,\nseg-1.ts?hash=abc\n"
        out, stats = rewrite_playlist(text, BASE, PORT)
        self.assertEqual(stats["segment"], 1)
        self.assertIn("do=segment", out)
        self.assertIn("hash%3Dabc", out)

    def test_cross_host_segment_preserved(self):
        text = "#EXTM3U\n#EXTINF:6.0,\nhttps://v14.wsyzyts.vip/202610/18/x/seg.ts\n"
        out, _ = rewrite_playlist(text, BASE, PORT)
        self.assertIn("wsyzyts.vip", out)

    def test_existing_proxy_uri_not_rewrapped(self):
        inner = f"http://127.0.0.1:{PORT}/proxy?do=segment&url=https%3A%2F%2Fa.example%2Fs.ts"
        text = f"#EXTM3U\n#EXTINF:6.0,\n{inner}\n"
        out, stats = rewrite_playlist(text, BASE, PORT)
        self.assertEqual(out.count("do=segment"), 1)
        self.assertEqual(stats["proxied_passthrough"], 1)


class AttributeUris(unittest.TestCase):
    def test_ext_x_key_relative(self):
        text = '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key.bin",IV=0x1\n#EXTINF:6.0,\nseg.ts\n'
        out, stats = rewrite_playlist(text, BASE, PORT)
        self.assertEqual(stats["attr"], 1)
        # 密钥是二进制，必须走 do=segment（不能按 m3u8 返回，否则播放器把 key 当清单解析）
        self.assertIn("do=segment", out)
        self.assertIn("key.bin", out)

    def test_ext_x_map_with_query(self):
        text = '#EXTM3U\n#EXT-X-MAP:URI="init.mp4?token=abc"\n'
        out, stats = rewrite_playlist(text, BASE, PORT)
        self.assertEqual(stats["attr"], 1)
        self.assertIn("do=segment", out)
        self.assertIn("init.mp4", out)
        self.assertIn("token%3Dabc", out)

    def test_ext_x_media_and_iframe(self):
        text = (
            "#EXTM3U\n"
            '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="en",URI="audio/en.m3u8"\n'
            '#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=1,URI="iframes.m3u8"\n'
            '#EXT-X-PART:DURATION=1.0,URI="part1.ts"\n'
        )
        out, stats = rewrite_playlist(text, BASE, PORT)
        self.assertEqual(stats["attr"], 3)
        self.assertIn("audio%2Fen.m3u8", out)
        self.assertIn("iframes.m3u8", out)
        self.assertIn("part1.ts", out)

    def test_two_uri_attrs_in_one_line(self):
        text = '#EXT-X-SESSION-DATA:DATA-ID="x",URI="a.json",URI="b.json"\n'
        out, stats = rewrite_playlist(text, BASE, PORT)
        self.assertEqual(stats["attr"], 2)


class RedirectBaseAndOrdering(unittest.TestCase):
    def test_effective_url_after_redirect_changes_relative_base(self):
        text = "#EXTM3U\n#EXTINF:6.0,\nseg.ts\n"
        redirected = "https://edge-2.example/other/path/index.m3u8"
        out, _ = rewrite_playlist(text, redirected, PORT)
        self.assertIn("edge-2.example", out)

    def test_line_endings_preserved(self):
        crlf = "#EXTM3U\r\n#EXTINF:6.0,\r\nseg.ts\r\n"
        out, _ = rewrite_playlist(crlf, BASE, PORT)
        self.assertIn("\r\n", out)
        self.assertEqual(out.count("\r\n"), crlf.count("\r\n"))

    def test_tags_without_uri_untouched(self):
        text = "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:6\n#EXTINF:6.0,\nseg.ts\n"
        out, _ = rewrite_playlist(text, BASE, PORT)
        self.assertIn("#EXT-X-VERSION:3", out)
        self.assertIn("#EXT-X-TARGETDURATION:6", out)


class CapabilityContract(unittest.TestCase):
    def test_only_hls_and_segment_registered(self):
        self.assertTrue(CAPABILITIES["direct"])
        self.assertTrue(CAPABILITIES["hls_proxy"])
        self.assertTrue(CAPABILITIES["segment_proxy"])
        self.assertFalse(CAPABILITIES["jar_proxy"])
        self.assertFalse(CAPABILITIES["drive_proxy"])

    def test_unregistered_capability_raises(self):
        for cap in ("jar_proxy", "drive_proxy", "unknown_cap"):
            with self.assertRaises(ValueError):
                capability_url(PORT, cap, BASE)

    def test_port_not_bound_blocks_url(self):
        with self.assertRaises(ValueError):
            capability_url(0, "hls_proxy", BASE)
        with self.assertRaises(ValueError):
            capability_url(-1, "segment_proxy", BASE)

    def test_registered_capability_builds_expected_kind(self):
        self.assertIn("do=m3u8", capability_url(PORT, "hls_proxy", BASE))
        self.assertIn("do=segment", capability_url(PORT, "segment_proxy", BASE))


class SecurityBoundaries(unittest.TestCase):
    def test_scheme_whitelist(self):
        for bad in ("file:///etc/passwd", "content://x", "ftp://a/b"):
            ok, reason = validate_target(bad)
            self.assertFalse(ok, bad)
            self.assertEqual(reason, "scheme_not_allowed")

    def test_loopback_and_metadata_blocked(self):
        for bad in ("http://127.0.0.1:8080/x", "http://localhost/x", "http://169.254.169.254/latest/meta-data/"):
            ok, reason = validate_target(bad)
            self.assertFalse(ok, bad)

    def test_public_target_allowed(self):
        ok, reason = validate_target(BASE)
        self.assertTrue(ok, reason)

    def test_already_proxy_detection(self):
        self.assertTrue(is_loopback_proxy(f"http://127.0.0.1:{PORT}/proxy?do=segment&url=x"))
        self.assertFalse(is_loopback_proxy(f"http://127.0.0.1:{PORT}/other"))
        self.assertFalse(is_loopback_proxy(BASE))

    def test_join_does_not_escape_with_protocol_relative(self):
        self.assertEqual(resolve_uri(BASE, "//evil.example/a.m3u8"), "https://evil.example/a.m3u8")


if __name__ == "__main__":
    unittest.main(verbosity=2)
