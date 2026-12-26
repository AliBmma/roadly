import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/geo.dart';
import 'search_service.dart';

/// Saved favourite places (home, work, ...), kept on the phone.
class Favorites {
  static const _key = 'waddini.favorites';
  static final List<Place> items = [];

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      items.clear();
      if (raw == null) return;
      for (final m in (jsonDecode(raw) as List)) {
        items.add(Place(m['n'] as String, (m['a'] ?? '') as String,
            LatLng((m['lat'] as num).toDouble(), (m['lng'] as num).toDouble()),
            source: 'favorite'));
      }
    } catch (_) {}
  }

  static Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _key,
        jsonEncode([
          for (final f in items)
            {'n': f.name, 'a': f.address, 'lat': f.location.lat, 'lng': f.location.lng}
        ]));
  }

  static int indexOf(Place place) => items.indexWhere((f) =>
      (f.location.lat - place.location.lat).abs() < 0.0002 &&
      (f.location.lng - place.location.lng).abs() < 0.0002);

  static bool contains(Place place) => indexOf(place) >= 0;

  static Future<void> add(Place place, String name) async {
    final i = indexOf(place);
    if (i >= 0) items.removeAt(i);
    items.insert(0, Place(name, place.address, place.location, source: 'favorite'));
    await _save();
  }

  static Future<void> remove(Place place) async {
    final i = indexOf(place);
    if (i >= 0) items.removeAt(i);
    await _save();
  }

  static Future<void> rename(Place place, String name) => add(place, name);
}
