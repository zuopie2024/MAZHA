void main() {
  const u = "http://127.0.0.1:-1/proxy?do=m3u8&url=https%253A%252F%252Fvip.ffzy-plays.com%252Fa%252Findex.m3u8";
  try {
    final p = Uri.parse(u);
    print("parsed ok port=${p.port} host=${p.host} path=${p.path}");
  } catch (e) {
    print("parse threw: ${e.runtimeType}: $e");
  }
  try {
    final p2 = Uri.parse("http://127.0.0.1:6678/proxy?do=m3u8&url=x");
    print("ok2 port=${p2.port}");
  } catch (e) {
    print("threw2: $e");
  }
}
