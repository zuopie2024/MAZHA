/// TVBox / drpy JS 蜘蛛的宿主库装载（P9k）。
///
/// JS 蜘蛛（`api` 形如 `js:https://…/xxx.js`、`csp_xxx.js`）几乎都会用到两类宿主能力：
/// 1. 第三方库：`cheerio`（HTML 选择器）、`CryptoJS`（摘要 / 加解密）；
/// 2. 海阔规则 DSL：`pdfh / pd / pdfa / pdfla`（TVBox 安卓侧 HtmlParser.java 的 JS 版）。
///
/// 这里把两者装进 Dart 侧进程内 QuickJS：
/// - 库源码从 `assets/js_lib/*.js` 读（`rootBundle`），按 CJS 包一层再执行，
///   结果挂到 `globalThis.__CHEERIO__ / __CRYPTOJS__`；
/// - DSL 是上游 `MisaTV/lib/services/js_spider/js_bootstrap.dart` 的 1:1 语义移植
///   （`:eq/:first/:last/:lt/:gt`、`--` 排除、`&&` 取 Text/Html/属性、url 拼接）。
///
/// 刻意**不**做的一件事：`req/http` 需要「同步回调宿主」的桥，而 flutter_js 的
/// `sendMessage` 是单向 fire-and-forget（没有返回值），所以网络仍留在 Dart 侧，
/// 由引擎按「请求-回放」的方式补，见 `JsSpiderEngine` 的说明。
library;

import 'dart:convert';

/// 把第三方库源码包成 CJS 模块并执行，返回值赋给 `globalThis[globalName]`。
String buildHostModuleScript({
  required String source,
  required String moduleId,
  required String globalName,
}) {
  final String b64 = base64Encode(utf8.encode(source));
  // 用 base64 传源码：库里有大量引号、反引号、正则与中文，直接内插会破坏 Dart 侧字符串。
  // 执行走 `new Function`（QuickJS 支持），这样源码只以数据形式出现一次。
  return '''
(function () {
  var G = globalThis;
  var src = '';
  try { src = G.__m3Decode ? G.__m3Decode("$b64") : ""; } catch (e) { src = ""; }
  if (!src) { G["$globalName"] = { __error: "宿主库源码解码失败：$moduleId" }; return; }
  var module = { exports: {} };
  var exports = module.exports;
  var requireStub = function (name) {
    return (G.__MODULES && G.__MODULES[name]) || {};
  };
  try {
    var fn = new Function("module", "exports", "require", src);
    fn.call(module.exports, module, module.exports, requireStub);
  } catch (e) {
    G["$globalName"] = { __error: String((e && e.message) || e) };
    return;
  }
  var out = module.exports;
  if (out && out.__esModule && out.default !== undefined) { out = out.default; }
  G["$globalName"] = out;
})();
''';
}

/// 把 UTF-8 字节按 base64 还原成 JS 字符串的引导（在 QuickJS 里没有 atob）。
const String kBase64BootstrapScript = r'''
(function () {
  var G = globalThis;
  if (G.__m3Decode) return;
  var T = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  G.__m3Decode = function (b64) {
    var out = [], chr = '', bytes = [], i, j;
    var clean = String(b64 || '').replace(/[^A-Za-z0-9+/=]/g, '');
    for (i = 0; i < clean.length; i += 4) {
      var e1 = T.indexOf(clean.charAt(i));
      var e2 = T.indexOf(clean.charAt(i + 1));
      var e3 = T.indexOf(clean.charAt(i + 2));
      var e4 = T.indexOf(clean.charAt(i + 3));
      bytes.push((e1 << 2) | (e2 >> 4));
      if (e3 !== -1) bytes.push(((e2 & 15) << 4) | (e3 >> 2));
      if (e4 !== -1) bytes.push(((e3 & 3) << 6) | e4);
    }
    var text = '';
    for (i = 0; i < bytes.length; i++) text += '%' + ('0' + (bytes[i] & 255).toString(16)).slice(-2);
    try { return decodeURIComponent(text); } catch (e) { return text; }
  };
})();
''';

/// 海阔规则 DSL（`pdfh / pd / pdfa / pdfla / joinUrl`）。
///
/// 与上游 `js_bootstrap.dart` 的差异只有两处，且都是「换实现不换语义」：
/// - 用 `globalThis.__CHEERIO__` 取库实例，而不是上游的 `require('cheerio.min.js')`；
/// - 没有 `req` 时 `pd` 只做 URL 拼接，不做「跨域抓取后解析」。
const String kHostDslScriptSource = r'''
(function () {
  var G = globalThis;
  function cheerio() {
    var c = G.__CHEERIO__;
    if (!c) throw new Error('宿主库未装载：cheerio');
    return c;
  }
  // 注意：引擎的宿主桩里已经有一个「只做字符串拼接」的 joinUrl，
  // 这里必须**无条件覆盖**——否则海阔规则里的根路径（`/vod/1`）会被拼成 `<base>/vod/1`。
  G.joinUrl = function (base, rel) {
      base = String(base || '');
      rel = String(rel || '');
      if (!rel) return base;
      if (/^(https?:|ftp:|magnet:|thunder:|ws:)/i.test(rel)) return rel;
      if (rel.indexOf('//') === 0) return 'https:' + rel;
      var m = /^(https?:\/\/[^\/]+)(\/[^?#]*)?/.exec(base);
      var origin = m ? m[1] : '';
      var path = (m && m[2]) ? m[2] : '/';
      if (rel.charAt(0) === '/') return origin + rel;
      var dir = path.replace(/[^\/]*$/, '');
      var parts = (dir + rel).split('/');
      var stack = [];
      for (var i = 0; i < parts.length; i++) {
        var p = parts[i];
        if (p === '' || p === '.') continue;
        if (p === '..') { if (stack.length > 0) stack.pop(); continue; }
        stack.push(p);
      }
      return origin + '/' + stack.join('/');
  };
  var joinUrl = G.joinUrl;

  var NOADD_INDEX = /:eq|:lt|:gt|:first|:last|^body$|^#/;
  var URLJOIN_ATTR = /(url|src|href|-original|-src|-play|-url|style)$/i;
  var SPECIAL_URL = /^(ftp|magnet|thunder|ws):/i;

  function parseInfo(nparse) {
    var info = { rule: nparse, index: 0, excludes: [], first: false, last: false, lt: null, gt: null };
    if (nparse.indexOf(':eq') >= 0) {
      info.rule = nparse.split(':')[0];
      var pos = nparse.split(':')[1] || '';
      if (info.rule.indexOf('--') >= 0) {
        var rules = info.rule.split('--');
        info.excludes = rules.slice(1);
        info.rule = rules[0];
      } else if (pos.indexOf('--') >= 0) {
        var rules2 = pos.split('--');
        info.excludes = rules2.slice(1);
        pos = rules2[0];
      }
      var m = /eq\(\s*(-?\d+)\s*\)/.exec(pos);
      info.index = m ? parseInt(m[1], 10) : 0;
    } else {
      if (nparse.indexOf('--') >= 0) {
        var rules3 = info.rule.split('--');
        info.excludes = rules3.slice(1);
        info.rule = rules3[0];
      }
      if (/:first(?![\w-])/.test(info.rule)) info.first = true;
      if (/:last(?![\w-])/.test(info.rule)) info.last = true;
      var lt = /:lt\((\d+)\)/.exec(info.rule);
      if (lt) info.lt = parseInt(lt[1], 10);
      var gt = /:gt\((\d+)\)/.exec(info.rule);
      if (gt) info.gt = parseInt(gt[1], 10);
      info.rule = info.rule.replace(/:(?:first|last)(?![\w-])/g, '').replace(/:lt\(\d+\)/g, '').replace(/:gt\(\d+\)/g, '');
    }
    return info;
  }

  function hikerToJq(parse, first) {
    if (parse.indexOf('&&') >= 0) {
      var parses = parse.split('&&');
      var out = [];
      for (var i = 0; i < parses.length; i++) {
        var pss = parses[i].split(' ');
        var ps = pss[pss.length - 1];
        if (!NOADD_INDEX.test(ps)) {
          if (!first && i >= parses.length - 1) out.push(parses[i]);
          else out.push(parses[i] + ':eq(0)');
        } else {
          out.push(parses[i]);
        }
      }
      return out.join(' ');
    }
    var pss2 = parse.split(' ');
    var ps2 = pss2[pss2.length - 1];
    if (!NOADD_INDEX.test(ps2) && first) return parse + ':eq(0)';
    return parse;
  }

  function selectOne($, nparse, prev) {
    var info = parseInfo(nparse);
    var rule = info.rule.trim();
    var ret;
    if (!prev || prev.length === 0) ret = rule ? $(rule) : $([]);
    else ret = rule ? prev.find(rule) : $([]);
    if (nparse.indexOf(':eq') >= 0) {
      var size = ret.length;
      ret = ret.eq(info.index < 0 ? size + info.index : info.index);
    }
    if (info.first) ret = ret.eq(0);
    else if (info.last) ret = ret.eq(-1);
    if (info.lt !== null) ret = ret.slice(0, info.lt);
    if (info.gt !== null) ret = ret.slice(info.gt + 1);
    if (info.excludes.length > 0 && ret.length > 0) {
      var clone = ret.clone();
      for (var i = 0; i < info.excludes.length; i++) {
        if (info.excludes[i]) clone.find(info.excludes[i]).remove();
      }
      ret = clone;
    }
    return ret;
  }

  function selectChain($, rule, first) {
    var jq = hikerToJq(rule, first);
    var ret = null;
    var segs = jq.split(' ');
    for (var i = 0; i < segs.length; i++) {
      if (!segs[i]) continue;
      ret = selectOne($, segs[i], ret);
      if (!ret || ret.length === 0) return null;
    }
    return ret;
  }

  function parseDomForUrl(html, rule, addUrl) {
    if (!html || !rule) return '';
    var ch = cheerio();
    var $ = ch.load(html);
    if (rule === 'body&&Text' || rule === 'Text') return $('body').text();
    if (rule === 'body&&Html' || rule === 'Html') return $.html();
    var option = '';
    // 与上游的唯一语义差异（有意为之并已文档化）：
    // `pdfla(html, '.list a', 'Text', 'href')` 里的 `href` 是**当前元素的属性名**，
    // 上游把它当 CSS 选择器去找 `<href>` 标签，结果恒为空；这里识别成「取属性」。
    if (/^[a-zA-Z_][\w-]*$/.test(rule) && rule !== 'Text' && rule !== 'Html') {
      option = rule;
      rule = '';
    } else if (rule.indexOf('&&') >= 0) {
      var rs = rule.split('&&');
      option = rs[rs.length - 1];
      rule = rs.slice(0, -1).join('&&');
    }
    var ret;
    if (!rule || !rule.trim()) {
      // 空规则 = 当前元素本身（解析片段时 body 的第一个子节点）。
      ret = $('body').children().first();
    } else {
      ret = selectChain($, rule.trim(), true);
    }
    if (!ret || ret.length === 0) return '';
    var result = '';
    if (option) {
      if (option === 'Text') result = ret.text();
      else if (option === 'Html') result = ret.html() || '';
      else {
        result = ret.attr(option) || '';
        if (option.toLowerCase().indexOf('style') >= 0 && result.indexOf('url(') >= 0) {
          var m = /url\((.*?)\)/.exec(result);
          if (m) result = m[1];
          if (result) result = result.replace(/^['"](.*)['"]$/, '$1');
        }
        if (result && addUrl) {
          if (URLJOIN_ATTR.test(option) && !SPECIAL_URL.test(result)) {
            if (result.indexOf('http') >= 0) result = result.substring(result.indexOf('http'));
            else result = joinUrl(addUrl, result);
          }
        }
      }
    } else {
      result = ret.length > 0 ? $.html(ret[0]) : '';
    }
    return result;
  }

  function parseDomForArray(html, rule) {
    if (!html || !rule) return [];
    var ch = cheerio();
    var $ = ch.load(html);
    var ret = selectChain($, rule, false);
    if (!ret || ret.length === 0) return [];
    var arr = ret.toArray();
    var out = [];
    for (var i = 0; i < arr.length; i++) out.push($.html(arr[i]));
    return out;
  }

  function parseDomForList(html, p1, listText, listUrl, addUrl) {
    if (!html || !p1) return [];
    var ch = cheerio();
    var $ = ch.load(html);
    var ret = selectChain($, p1, false);
    if (!ret || ret.length === 0) return [];
    var arr = ret.toArray();
    var out = [];
    for (var i = 0; i < arr.length; i++) {
      var it = $.html(arr[i]);
      out.push(parseDomForUrl(it, listText, '').trim() + '$' + parseDomForUrl(it, listUrl, addUrl));
    }
    return out;
  }

  G.pdfh = function (html, rule) { return parseDomForUrl(html, rule, ''); };
  G.pd = function (html, rule, addUrl) { return parseDomForUrl(html, rule, addUrl || ''); };
  G.pdfa = function (html, rule) { return parseDomForArray(html, rule); };
  G.pdfla = function (html, p1, listText, listUrl, addUrl) {
    return parseDomForList(html, p1, listText, listUrl, addUrl || '');
  };
  if (!G.cheerio) {
    try {
      Object.defineProperty(G, 'cheerio', { configurable: true, get: function () { return G.__CHEERIO__; } });
    } catch (e) { G.cheerio = null; }
  }
})();
''';
