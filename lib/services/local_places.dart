import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../utils/arabic.dart';
import '../utils/categories.dart';
import '../utils/geo.dart';

class LocalPlace {
  final String nameAr;
  final String nameEn;
  final LatLng location;
  final String kind;
  final String area; // neighbourhood, e.g. المنصور
  final List<String> nameTokens; // normalised name words (+ alternatives)
  final List<String> extraTokens; // type words + area
  final List<String> latinTokens; // Arabic names in Latin letters (khld)
  final int wordCount; // words in the shown name
  final String gov; // governorate slug, e.g. baghdad
  final int rank; // 0..99, how well known the place is
  final String category; // restaurant, cafe, mall… ('' when none)
  const LocalPlace(this.nameAr, this.nameEn, this.location, this.kind,
      this.area, this.nameTokens, this.extraTokens, this.latinTokens, this.wordCount,
      [this.gov = '', this.rank = 0, this.category = '']);

  String get displayName => nameAr.isNotEmpty ? nameAr : nameEn;
}

List<String> _tokens(String normalized) => normalized
    .split(' ')
    .map(stripArticle)
    .where((t) => t.isNotEmpty)
    .toSet()
    .toList();

/// Name words plus each pair of neighbouring words joined, so "سوبر ماركت"
/// and "سوبرماركت" (or "بنزين خانه" / "بنزينخانه") find each other.
List<String> _nameTokens(String normalized) {
  final t = _tokens(normalized);
  final words = normalized.split(' ').map(stripArticle).where((w) => w.isNotEmpty).toList();
  for (var i = 0; i + 1 < words.length; i++) {
    t.add(words[i] + words[i + 1]);
  }
  return t;
}

List<LocalPlace> _parse(String raw) {
  final list = jsonDecode(raw) as List;
  final out = <LocalPlace>[];
  for (final e in list) {
    final r = e as List;
    String at(int i) => r.length > i ? (r[i] ?? '').toString() : '';
    final ar = at(0), en = at(1), kind = at(4), alt = at(5), area = at(6);
    final names = normalizeSearch('$ar $en $alt');
    final nameToks = _nameTokens(names);
    // English words for Arabic place words ("مجمع سكني" → complex residential).
    final english = StringBuffer();
    final latin = <String>{};
    for (final t in nameToks) {
      final enWords = arabicToEnglishWords[t];
      if (enWords != null) english.write(' $enWords');
      if (!isLatinWord(t)) {
        final sk = arabicSkeleton(t);
        if (sk.length >= 2) latin.add(sk);
      }
    }
    final govAr = governorateNamesAr[at(7)] ?? '';
    final extra = normalizeSearch(
        '${kindLabelAr(kind)} ${kindSynonymsAr(kind)} ${kind.replaceAll(RegExp('[=_]'), ' ')} $area $govAr$english');
    out.add(LocalPlace(
      ar,
      en,
      LatLng((r[2] as num).toDouble(), (r[3] as num).toDouble()),
      kind,
      area,
      nameToks,
      _tokens(extra),
      latin.toList(),
      math.max(1, _tokens(normalizeSearch(ar.isNotEmpty ? ar : en)).length),
      at(7),
      r.length > 8 && r[8] is num ? (r[8] as num).toInt() : 0,
      categoryOf(kind),
    ));
  }
  return out;
}

/// Edit distance with an early exit once it exceeds [max].
int _distance(String a, String b, int max) {
  if ((a.length - b.length).abs() > max) return max + 1;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  var cur = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    cur[0] = i;
    var rowMin = cur[0];
    final ca = a.codeUnitAt(i - 1);
    for (var j = 1; j <= b.length; j++) {
      final cost = ca == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = math.min(
          math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
      if (cur[j] < rowMin) rowMin = cur[j];
    }
    if (rowMin > max) return max + 1;
    final t = prev;
    prev = cur;
    cur = t;
  }
  return prev[b.length];
}

/// How well one typed word matches a list of tokens (0 = no match).
double _wordScore(String w, List<String> tokens, {required bool fuzzy}) {
  var best = 0.0;
  final maxTypos = w.length >= 7 ? 2 : (w.length >= 4 ? 1 : 0);
  for (final t in tokens) {
    if (t == w) return 10;
    if (t.startsWith(w)) {
      best = math.max(best, 7 + w.length / t.length);
    } else if (w.length >= 3 && t.contains(w)) {
      best = math.max(best, 5.0);
    } else if (fuzzy && best < 6 && w.length >= 3 && looseArabic(t) == looseArabic(w)) {
      best = 6; // same word spelt with sound-alike letters (ظ/ض, ق/ك …)
    } else if (fuzzy && maxTypos > 0 && best < 4) {
      // A typo in a whole word, or in the start of a longer word.
      final prefix = t.length > w.length + 1 ? t.substring(0, w.length) : t;
      if (_distance(looseArabic(w), looseArabic(prefix), maxTypos) <= maxTypos) best = 4;
    }
  }
  return best;
}

/// Arabic names of Iraq's governorates, by the slug used in the place files.
const governorateNamesAr = {
  'baghdad': 'بغداد', 'basra': 'البصرة', 'nineveh': 'نينوى', 'erbil': 'أربيل',
  'sulaymaniyah': 'السليمانية', 'duhok': 'دهوك', 'kirkuk': 'كركوك', 'anbar': 'الأنبار',
  'babil': 'بابل', 'karbala': 'كربلاء', 'najaf': 'النجف', 'diyala': 'ديالى',
  'saladin': 'صلاح الدين', 'wasit': 'واسط', 'qadisiyah': 'الديوانية', 'dhi-qar': 'ذي قار',
  'maysan': 'ميسان', 'muthanna': 'المثنى', 'halabja': 'حلبجة',
};

/// One governorate's place file (from governorates.json).
class GovernorateInfo {
  final String slug, nameAr, nameEn;
  final int count, bytes;
  final List<List<List<double>>> rings; // outline, [lng, lat] points
  final List<double>? bbox; // west, south, east, north
  const GovernorateInfo(this.slug, this.nameAr, this.nameEn, this.count, this.bytes, this.rings,
      [this.bbox]);

  bool contains(LatLng p) {
    if (rings.isEmpty) {
      // No outline: fall back to the box around the governorate.
      final b = bbox;
      return b != null && b.length == 4 &&
          p.lng >= b[0] && p.lat >= b[1] && p.lng <= b[2] && p.lat <= b[3];
    }
    var inside = false;
    for (final ring in rings) {
      for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        final xi = ring[i][0], yi = ring[i][1], xj = ring[j][0], yj = ring[j][1];
        if ((yi > p.lat) != (yj > p.lat) &&
            p.lng < (xj - xi) * (p.lat - yi) / (yj - yi) + xi) {
          inside = !inside;
        }
      }
    }
    return inside;
  }
}

List<GovernorateInfo> _parseGovs(String raw) {
  final out = <GovernorateInfo>[];
  final list = (jsonDecode(raw) as Map)['governorates'] as List? ?? const [];
  for (final g in list) {
    final m = (g as Map).cast<String, dynamic>();
    final rings = <List<List<double>>>[];
    final o = m['outline'] as Map?;
    List<List<double>> ring(List r) =>
        [for (final p in r) [((p as List)[0] as num).toDouble(), (p[1] as num).toDouble()]];
    if (o != null && o['type'] == 'Polygon') {
      for (final r in o['coordinates'] as List) {
        rings.add(ring(r as List));
      }
    } else if (o != null && o['type'] == 'MultiPolygon') {
      for (final poly in o['coordinates'] as List) {
        for (final r in poly as List) {
          rings.add(ring(r as List));
        }
      }
    }
    out.add(GovernorateInfo(m['slug'] as String, (m['ar'] ?? '') as String,
        (m['en'] ?? '') as String, (m['count'] as num?)?.toInt() ?? 0,
        (m['bytes'] as num?)?.toInt() ?? 0, rings,
        (m['bbox'] as List?)?.map((v) => (v as num).toDouble()).toList()));
  }
  return out;
}

/// Offline index of places in Iraq, built from open data (OpenStreetMap,
/// Overture Maps, GeoNames, Wikidata) by tool/build_iraq_places.py.
///
/// Baghdad and the important places of all Iraq come inside the app. Other
/// governorates are downloaded once (automatically for the one you are in,
/// or from Settings) and then work without internet.
///
/// Search is forgiving: partial words, spelling mistakes, missing words,
/// place types ("مستشفى", "بنزينخانة") and area names ("المنصور") all work.
class LocalPlaces {
  static const _releaseUrl =
      'https://github.com/AliBmma/roadly/releases/download/places';

  static List<LocalPlace> _all = const [];
  static final _keys = <String>{};
  static final loadedGovs = <String>{};
  static List<GovernorateInfo> governorates = const [];
  static Future<void>? _loading;
  static final _downloading = <String, Future<bool>>{};

  static int get count => _all.length;

  static void _add(List<LocalPlace> list) {
    final merged = List<LocalPlace>.of(_all);
    for (final p in list) {
      final k = '${p.nameAr}|${p.nameEn}|${p.location.lat.toStringAsFixed(3)}|${p.location.lng.toStringAsFixed(3)}';
      if (_keys.add(k)) merged.add(p);
    }
    _all = merged;
  }

  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}/places');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<void> load() {
    return _loading ??= () async {
      try {
        governorates = _parseGovs(await rootBundle.loadString('assets/places/governorates.json'));
      } catch (_) {}
      for (final f in const ['baghdad', 'national']) {
        try {
          final raw = await rootBundle.loadString('assets/places/$f.json');
          _add(await compute(_parse, raw));
          if (f == 'baghdad') loadedGovs.add('baghdad');
        } catch (e) {
          debugPrint('LocalPlaces $f failed: $e');
        }
      }
      // Governorates downloaded earlier.
      try {
        final dir = await _dir();
        await for (final f in dir.list()) {
          final name = f.path.split('/').last;
          final m = RegExp(r'^gov-(.+)\.json$').firstMatch(name);
          if (m == null || loadedGovs.contains(m.group(1))) continue;
          _add(await compute(_parse, await File(f.path).readAsString()));
          loadedGovs.add(m.group(1)!);
        }
      } catch (e) {
        debugPrint('LocalPlaces downloads failed: $e');
      }
    }();
  }

  /// Governorate that contains [p], if known.
  static GovernorateInfo? governorateAt(LatLng p) {
    for (final g in governorates) {
      if (g.contains(p)) return g;
    }
    return null;
  }

  static Future<bool> isDownloaded(String slug) async =>
      slug == 'baghdad' || await File('${(await _dir()).path}/gov-$slug.json').exists();

  /// Makes sure the places around [p] are loaded, downloading them if needed.
  static Future<void> ensureAround(LatLng p) async {
    await load();
    final g = governorateAt(p);
    if (g == null || loadedGovs.contains(g.slug)) return;
    await download(g.slug);
  }

  /// Downloads one governorate's places (about 1–10 MB compressed).
  static Future<bool> download(String slug, {void Function(double)? onProgress}) {
    return _downloading[slug] ??= () async {
      try {
        final client = http.Client();
        final res = await client.send(http.Request('GET', Uri.parse('$_releaseUrl/gov-$slug.json.gz')));
        if (res.statusCode != 200) return false;
        final total = res.contentLength ?? 0;
        final bytes = <int>[];
        await for (final chunk in res.stream) {
          bytes.addAll(chunk);
          if (total > 0) onProgress?.call(bytes.length / total);
        }
        client.close();
        final raw = utf8.decode(gzip.decode(bytes));
        final list = await compute(_parse, raw);
        await File('${(await _dir()).path}/gov-$slug.json').writeAsString(raw);
        if (!loadedGovs.contains(slug)) {
          _add(list);
          loadedGovs.add(slug);
        }
        return true;
      } catch (e) {
        debugPrint('LocalPlaces download $slug failed: $e');
        return false;
      } finally {
        _downloading.remove(slug);
      }
    }();
  }

  /// Removes a downloaded governorate (it stops working offline).
  static Future<void> remove(String slug) async {
    if (slug == 'baghdad') return;
    final f = File('${(await _dir()).path}/gov-$slug.json');
    if (await f.exists()) await f.delete();
    _all = _all.where((p) => p.gov != slug || p.rank >= 30).toList();
    loadedGovs.remove(slug);
    _keys
      ..clear()
      ..addAll(_all.map((p) =>
          '${p.nameAr}|${p.nameEn}|${p.location.lat.toStringAsFixed(3)}|${p.location.lng.toStringAsFixed(3)}'));
  }

  static final _poiKind = RegExp(
      r'^(amenity|shop|tourism|leisure|office|healthcare|historic|craft|overture|aeroway)=');

  /// Shops, restaurants and other points of interest inside a box, best known
  /// first, for drawing on the map.
  static List<LocalPlace> inBox(double south, double west, double north, double east,
      {int limit = 1500}) {
    final out = <LocalPlace>[];
    for (final p in _all) {
      final l = p.location;
      if (l.lat < south || l.lat > north || l.lng < west || l.lng > east) continue;
      if (p.category.isEmpty && !_poiKind.hasMatch(p.kind)) continue;
      out.add(p);
    }
    out.sort((a, b) => b.rank.compareTo(a.rank));
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  /// Nearest places of one category (restaurants, cafés…), closest first.
  static Future<List<LocalPlace>> nearestOf(String category, LatLng near, {int limit = 40}) async {
    await load();
    final hits = <MapEntry<double, LocalPlace>>[];
    for (final p in _all) {
      if (p.category == category) hits.add(MapEntry(haversine(near, p.location), p));
    }
    hits.sort((a, b) => a.key.compareTo(b.key));
    final out = <LocalPlace>[];
    for (final h in hits) {
      final n = normalizeSearch(h.value.displayName);
      // The same place from two sources a few metres apart counts once.
      if (out.any((o) => normalizeSearch(o.displayName) == n && haversine(o.location, h.value.location) < 300)) {
        continue;
      }
      out.add(h.value);
      if (out.length >= limit) break;
    }
    return out;
  }

  static Future<List<LocalPlace>> search(String query,
      {LatLng? near, int limit = 20}) async {
    await load();
    final all = _tokens(normalizeSearch(query));
    // "وين اقرب بنزينخانه" → wants the nearest fuel station.
    final wantsNearest = all.any((w) => nearWords.contains(w) || nearWords.contains('ال$w'));
    var words = all
        .where((w) => !queryFillerWords.contains(w) && !nearWords.contains(w) && !nearWords.contains('ال$w'))
        .toList();
    if (words.isEmpty) words = all;
    if (words.isEmpty || _all.isEmpty) return const [];

    var results = _run(words, near, limit, fuzzy: false, nearest: wantsNearest);
    if (results.length < limit ~/ 2) {
      // Not enough exact or partial hits: also allow spelling mistakes.
      results = _run(words, near, limit, fuzzy: true, nearest: wantsNearest);
    }
    return results;
  }

  static List<LocalPlace> _run(List<String> words, LatLng? near, int limit,
      {required bool fuzzy, bool nearest = false}) {
    // With several words, a place may miss some of them ("missing info").
    final needed = words.length <= 1 ? 1 : (words.length * 0.6).ceil();
    final scored = <MapEntry<double, LocalPlace>>[];
    for (final p in _all) {
      var matched = 0;
      var nameHits = 0;
      var score = 0.0;
      for (final w in words) {
        var s = _wordScore(w, p.nameTokens, fuzzy: fuzzy);
        // English letters typed for an Arabic-only name (Khiloud → خلود).
        if (s == 0 && isLatinWord(w)) {
          final sk = latinSkeleton(w);
          if (sk.length >= 2) {
            s = _wordScore(sk, p.latinTokens, fuzzy: fuzzy) * 0.8;
          }
        }
        if (s > 0) {
          matched++;
          nameHits++;
          score += s;
          continue;
        }
        final e = _wordScore(w, p.extraTokens, fuzzy: fuzzy);
        if (e > 0) {
          matched++;
          score += e * 0.6; // type / area words count a bit less
        }
      }
      if (matched < needed) continue;
      if (nameHits == 0 && words.length > 1) score -= 2;
      if (nameHits == words.length) score += 6; // every word is in the name
      if (nameHits == words.length &&
          p.wordCount == words.length &&
          _tokens(normalizeSearch(p.displayName)).join(' ') == words.join(' ')) {
        score += 3; // the exact name
      }
      score -= (words.length - matched) * 4;
      if (p.kind.startsWith('place=')) score += 2;
      score -= p.wordCount * 0.4; // prefer short, precise names
      score += p.rank / 10; // well-known places first (cities, big hospitals…)
      if (near != null) {
        // Near places first, but a famous city 300 km away still beats a
        // shop named after it; "nearest …" makes distance count much more.
        final d = haversine(near, p.location);
        score -= nearest ? d / 600 : math.log(1 + d / 1000) / math.ln2 * 1.2;
      }
      scored.add(MapEntry(score, p));
    }
    scored.sort((a, b) => b.key.compareTo(a.key));
    return [for (final e in scored.take(limit)) e.value];
  }
}
