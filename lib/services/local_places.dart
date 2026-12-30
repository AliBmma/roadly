import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../utils/arabic.dart';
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
  const LocalPlace(this.nameAr, this.nameEn, this.location, this.kind,
      this.area, this.nameTokens, this.extraTokens, this.latinTokens, this.wordCount);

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
    final extra = normalizeSearch(
        '${kindLabelAr(kind)} ${kindSynonymsAr(kind)} ${kind.replaceAll(RegExp('[=_]'), ' ')} $area$english');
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

/// Offline index of Baghdad places and streets from OpenStreetMap,
/// bundled into the app at build time (assets/places/baghdad.json).
///
/// Search is forgiving: partial words, spelling mistakes, missing words,
/// place types ("مستشفى", "بنزينخانة") and area names ("المنصور") all work.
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
      if (near != null) {
        // -1 per 4 km; "nearest …" makes distance count much more
        score -= haversine(near, p.location) / (nearest ? 600 : 4000);
      }
      scored.add(MapEntry(score, p));
    }
    scored.sort((a, b) => b.key.compareTo(a.key));
    return [for (final e in scored.take(limit)) e.value];
  }
}
