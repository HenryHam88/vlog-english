import 'dart:convert';

import '../models/models.dart';

/// Parses DeepSeek organize-batch JSON. Timestamps are not present in the
/// payload and must never be inferred here — the caller merges by id only.
class OrganizeJson {
  OrganizeJson._();

  static List<OrganizePatch> parse(String body) {
    final decoded = jsonDecode(_stripFences(body));
    final list = _asList(decoded);
    final patches = <OrganizePatch>[];
    for (final item in list) {
      if (item is! Map) continue;
      final map = item.cast<dynamic, dynamic>();
      final id = '${map['id'] ?? map['index'] ?? map['i'] ?? ''}'.trim();
      if (id.isEmpty) continue;
      final en = _str(map['en'] ?? map['english'] ?? map['text'] ?? map['cleaned']);
      final zh = _str(map['zh'] ?? map['chinese'] ?? map['translation'] ?? map['cn']);
      if (en == null && zh == null) continue;
      patches.add(OrganizePatch(id: id, en: en, zh: zh));
    }
    return patches;
  }

  static String _stripFences(String body) {
    var t = body.trim();
    final fence = RegExp(r'^```(?:json)?\s*([\s\S]*?)\s*```$', multiLine: true);
    final m = fence.firstMatch(t);
    if (m != null) t = m.group(1)!.trim();
    return t;
  }

  static List<dynamic> _asList(dynamic decoded) {
    if (decoded is List) return decoded;
    if (decoded is Map) {
      for (final key in ['sentences', 'items', 'data', 'result', 'results']) {
        final v = decoded[key];
        if (v is List) return v;
      }
    }
    return const [];
  }

  static String? _str(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }
}
