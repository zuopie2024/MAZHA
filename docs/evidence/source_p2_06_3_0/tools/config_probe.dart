// SOURCE-P2-06-3-0 read-only probe: compute the *current* config fingerprint with
// the real implementation (lib/config/config_fingerprint.dart) and dump the 48-site
// capability matrix. No production code is modified.
//
// Usage (from M3CatVod/):
//   dart run docs/evidence/source_p2_06_3_0/tools/config_probe.dart
import 'dart:convert';
import 'dart:io';

import 'package:m3_catvod/config/config_fingerprint.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

String _esc(Object? v) {
  final s = v == null ? '' : '$v';
  if (s.contains(',') || s.contains('"') || s.contains('\n')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

void main(List<String> args) {
  final root = Directory.current.path;
  final evDir = '$root/docs/evidence/source_p2_06_3_0';
  final raw = File('$evDir/sub_config_raw.json').readAsStringSync();
  final map = jsonDecode(raw) as Map<String, dynamic>;
  final config = TvBoxConfig.fromJson(map);

  final fpAll = fingerprintOf(config);
  final fpEffective = fingerprintOf(config, disabledSites: const {'seed'});

  final lines = <String>[];
  lines.add('sites=${config.sites.length}');
  lines.add('lives=${config.lives.length} parses=${config.parses.length}');
  lines.add('fp_all=${fpAll.version}');
  lines.add('fp_effective=${fpEffective.version} '
      '(disabled={"seed"})');
  lines.add('content_all=${fpAll.content} enabled_all=${fpAll.enabled}');
  lines.add('content_eff=${fpEffective.content} enabled_eff=${fpEffective.enabled}');
  lines.add('enabled_sites=${fpEffective.enabledCount}');
  lines.add('same_content=${fpAll.content == fpEffective.content}');
  final out = StringBuffer();
  for (final l in lines) {
    out.writeln(l);
    stdout.writeln(l);
  }

  final csv = StringBuffer();
  csv.writeln('idx,siteKey,name,type,api,searchable,quickSearch,filterable,'
      'playerType,ext_present,ext_len,has_json_ext,api_shared');
  final apiCount = <String, int>{};
  for (final s in config.sites) {
    final api = s.api ?? '';
    apiCount.update(api, (v) => v + 1, ifAbsent: () => 1);
  }
  var i = 0;
  for (final s in config.sites) {
    i++;
    final ext = s.ext;
    final extPresent = ext != null && ext.trim().isNotEmpty;
    final extLen = extPresent ? ext!.length : 0;
    final hasJsonExt = extPresent && ext!.trimLeft().startsWith('{');
    csv.writeln([
      i,
      _esc(s.key),
      _esc(s.name),
      s.type,
      _esc(s.api ?? ''),
      s.searchable,
      s.quickSearch,
      s.filterable,
      _esc(s.playerType),
      extPresent ? 1 : 0,
      extLen,
      hasJsonExt ? 1 : 0,
      apiCount[s.api ?? ''] ?? 1,
    ].join(','));
  }
  File('$evDir/site_matrix_p2_06_3_0.csv').writeAsStringSync(csv.toString());
  File('$evDir/fp_proof.txt').writeAsStringSync(out.toString());
  stdout.writeln('wrote site_matrix_p2_06_3_0.csv (${config.sites.length} rows)');
}
