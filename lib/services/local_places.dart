import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../utils/arabic.dart';
import '../utils/geo.dart';

class LocalPlace {
  final String nameAr;
  final String nameEn;
  final LatLng location;
  final String kind;
  final String key; // normalised search text
  const LocalPlace(this.nameAr, this.nameEn, this.location, this.kind, this.key);

  String get displayName => nameAr.isNotEmpty ? nameAr : nameEn;
}

List<LocalPlace> _parse(String raw) {
  final list = jsonDecode(raw) as List;
  final out = <LocalPlace>[];
  for (final e in list) {
    final r = e as List;
    final ar = (r[0] ?? '').toString();
    final en = (r[1] ?? '').toString();
    final key = ' ${normalizeSearch('$ar $en')} ';
    out.add(LocalPlace(
      ar,
      en,
      LatLng((r[2] as num).toDouble(), (r[3] as num).toDouble()),
      (r.length > 4 ? r[4] : '').toString(),
      key,
    ));
  }
  return out;
}

/// Offline index of Baghdad places and streets from OpenStreetMap,
/// bundled into the app at build time (assets/places/baghdad.json).
class LocalPlaces {
  static List<LocalPlace> _all = const [];
  static Future<void>? _loading;

  static int get count => _all.length;

  static Future<void> load() {
    return _loading ??= () async {
      try {
        final raw = await rootBundle.loadString('assets/places/baghdad.json');
        _all = await compute(_parse, raw);
      } catch (e) {
        debugPrint('LocalPlaces load failed: $e');
      }
    }();
  }

  static Future<List<LocalPlace>> search(String query,
      {LatLng? near, int limit = 15}) async {
    await load();
    final q = normalizeSearch(query);
    if (q.isEmpty || _all.isEmpty) return const [];
    final words = q.split(' ').map(stripArticle).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const [];

    final scored = <MapEntry<double, LocalPlace>>[];
    for (final p in _all) {
      final key = p.key;
      var ok = true;
      var score = 0.0;
      for (final w in words) {
        final i = key.indexOf(w);
        if (i < 0) {
          ok = false;
          break;
        }
        // Bonus when the word starts a word in the name ("ال" counts as start).
        final before = key.substring(i >= 3 ? i - 3 : 0, i);
        if (before.endsWith(' ') || before.endsWith(' ال')) score += 3;
      }
      if (!ok) continue;
      if (key.trim() == q) score += 10;
      if (p.kind.startsWith('place=')) score += 2;
      score -= key.length / 40; // shorter names = closer match
      if (near != null) {
        score -= haversine(near, p.location) / 5000; // -1 per 5 km
      }
      scored.add(MapEntry(score, p));
    }
    scored.sort((a, b) => b.key.compareTo(a.key));
    return [for (final e in scored.take(limit)) e.value];
  }
}
