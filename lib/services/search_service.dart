import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../utils/arabic.dart';
import '../utils/geo.dart';
import 'local_places.dart';

class Place {
  final String name;
  final String address;
  final LatLng location;
  final String source; // 'osm-local', 'mapbox', 'photon', 'nominatim'
  const Place(this.name, this.address, this.location, {this.source = ''});
}

/// Arabic-first place search that merges several sources:
///  1. Offline OpenStreetMap index of Baghdad bundled in the app
///  2. Mapbox Search Box (POIs + addresses)
///  3. Photon (OpenStreetMap, komoot)
///  4. Nominatim (OpenStreetMap)
class SearchService {
  static const _ua = 'Taiz-navigation/1.0 (https://www.aicelliq.com)';
  static const _searchLang = 'ar';

  // Iraq: west, south, east, north.
  static const _w = 38.79, _s = 29.06, _e = 48.80, _n = 37.39;
  static const _bboxParam = '38.79,29.06,48.80,37.39';

  static bool _inIraq(LatLng p) =>
      p.lng >= _w && p.lng <= _e && p.lat >= _s && p.lat <= _n;

  final http.Client _client;
  DateTime _lastNominatim = DateTime.fromMillisecondsSinceEpoch(0);

  SearchService([http.Client? client]) : _client = client ?? http.Client();

  Future<List<Place>> search(String query, {LatLng? near}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    // Rank around the driver when in Iraq, otherwise Baghdad's centre.
    final center = (near != null && _inIraq(near))
        ? near
        : const LatLng(AppConfig.defaultLat, AppConfig.defaultLng);

    final results = await Future.wait<List<Place>>([
      _local(q, center),
      _safe(_mapbox(q, center)),
      _safe(_photon(q, center)),
      _safe(_nominatim(q)),
    ]);
    final local = results[0];

    // Best local matches first, then online sources, then the rest.
    // Online sources are filtered to Iraq too.
    List<Place> inCity(List<Place> l) =>
        l.where((p) => _inIraq(p.location)).toList();
    final ordered = <Place>[
      ...local.take(8),
      ...inCity(results[1]),
      ...inCity(results[2]),
      ...inCity(results[3]),
      ...local.skip(8),
    ];
    return _dedupe(ordered).take(30).toList();
  }

  Future<Place?> reverse(LatLng p) async {
    try {
      final res = await _mapboxGet('/search/geocode/v6/reverse', {
        'longitude': p.lng.toString(),
        'latitude': p.lat.toString(),
        'limit': '1',
        'language': _searchLang,
        'access_token': AppConfig.mapboxToken,
      });
      if (res.isEmpty) return null;
      return Place(res.first.name, res.first.address, p, source: 'mapbox');
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------

  Future<List<Place>> _safe(Future<List<Place>> f) async {
    try {
      return await f.timeout(const Duration(seconds: 7));
    } catch (_) {
      return const <Place>[];
    }
  }

  /// Nearest places of a category (restaurants, cafés, malls…).
  Future<List<Place>> category(String id, {LatLng? near}) async {
    final center = (near != null && _inIraq(near))
        ? near
        : const LatLng(AppConfig.defaultLat, AppConfig.defaultLng);
    if (near != null) await LocalPlaces.ensureAround(near);
    return _toPlaces(await LocalPlaces.nearestOf(id, center));
  }

  Future<List<Place>> _local(String q, LatLng center) async =>
      _toPlaces(await LocalPlaces.search(q, near: center, limit: 25));

  List<Place> _toPlaces(List<LocalPlace> hits) {
    return [
      for (final h in hits)
        Place(
          h.displayName,
          <String>{
            kindLabelAr(h.kind),
            h.area,
            governorateNamesAr[h.gov] ?? '',
            if (h.nameAr.isNotEmpty && h.nameEn.isNotEmpty) h.nameEn,
          }.where((s) => s.isNotEmpty).join(' · '),
          h.location,
          source: 'osm-local',
        ),
    ];
  }

  Future<List<Place>> _mapbox(String q, LatLng center) async {
    if (!AppConfig.hasMapbox) return const [];
    final params = <String, String>{
      'q': q,
      'limit': '8',
      'language': _searchLang,
      'country': 'iq',
      'bbox': _bboxParam,
      'proximity': '${center.lng},${center.lat}',
      'access_token': AppConfig.mapboxToken,
    };
    try {
      final res = await _mapboxGet('/search/searchbox/v1/forward', params);
      if (res.isNotEmpty) return res;
    } catch (_) {}
    return _mapboxGet('/search/geocode/v6/forward', params);
  }

  Future<List<Place>> _mapboxGet(
      String path, Map<String, String> params) async {
    final uri = Uri.https('api.mapbox.com', path, params);
    final res = await _client.get(uri).timeout(const Duration(seconds: 7));
    if (res.statusCode != 200) throw Exception('Mapbox ${res.statusCode}');
    final body =
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final out = <Place>[];
    for (final f in (body['features'] as List? ?? const [])) {
      final fm = (f as Map).cast<String, dynamic>();
      final coords = (fm['geometry'] as Map?)?['coordinates'] as List?;
      if (coords == null || coords.length < 2) continue;
      final props = (fm['properties'] as Map?)?.cast<String, dynamic>() ?? {};
      out.add(Place(
        (props['name'] ?? props['full_address'] ?? '').toString(),
        (props['full_address'] ?? props['place_formatted'] ?? '').toString(),
        LatLng((coords[1] as num).toDouble(), (coords[0] as num).toDouble()),
        source: 'mapbox',
      ));
    }
    return out;
  }

  /// Photon: fast OpenStreetMap search-as-you-type.
  Future<List<Place>> _photon(String q, LatLng center) async {
    final uri = Uri.https('photon.komoot.io', '/api/', {
      'q': q,
      'limit': '8',
      'lat': center.lat.toString(),
      'lon': center.lng.toString(),
      'bbox': _bboxParam, // Iraq only
    });
    final res = await _client.get(uri, headers: {'User-Agent': _ua});
    if (res.statusCode != 200) return const [];
    final body =
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final out = <Place>[];
    for (final f in (body['features'] as List? ?? const [])) {
      final fm = (f as Map).cast<String, dynamic>();
      final coords = (fm['geometry'] as Map?)?['coordinates'] as List?;
      if (coords == null || coords.length < 2) continue;
      final p = (fm['properties'] as Map?)?.cast<String, dynamic>() ?? {};
      final name = (p['name'] ?? p['street'] ?? '').toString();
      if (name.isEmpty) continue;
      final address = [p['street'], p['district'], p['city'], p['state']]
          .where((s) => s != null && s.toString().isNotEmpty && s != name)
          .join('، ');
      out.add(Place(
        name,
        address,
        LatLng((coords[1] as num).toDouble(), (coords[0] as num).toDouble()),
        source: 'photon',
      ));
    }
    return out;
  }

  /// Nominatim (OpenStreetMap). The public server allows ~1 request/second.
  Future<List<Place>> _nominatim(String q) async {
    if (q.length < 3) return const [];
    final now = DateTime.now();
    if (now.difference(_lastNominatim) < const Duration(milliseconds: 1100)) {
      return const [];
    }
    _lastNominatim = now;
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': q,
      'format': 'jsonv2',
      'accept-language': 'ar',
      'countrycodes': 'iq',
      'limit': '8',
      'viewbox': '38.79,37.39,48.80,29.06', // Iraq only
      'bounded': '1',
    });
    final res = await _client.get(uri, headers: {'User-Agent': _ua});
    if (res.statusCode != 200) return const [];
    final list = jsonDecode(utf8.decode(res.bodyBytes)) as List;
    final out = <Place>[];
    for (final e in list) {
      final m = (e as Map).cast<String, dynamic>();
      final lat = double.tryParse(m['lat']?.toString() ?? '');
      final lng = double.tryParse(m['lon']?.toString() ?? '');
      if (lat == null || lng == null) continue;
      final display = (m['display_name'] ?? '').toString();
      var name = (m['name'] ?? '').toString();
      if (name.isEmpty) name = display.split('،').first.split(',').first;
      out.add(Place(name, display, LatLng(lat, lng), source: 'nominatim'));
    }
    return out;
  }

  List<Place> _dedupe(List<Place> places) {
    final out = <Place>[];
    for (final p in places) {
      if (p.name.trim().isEmpty) continue;
      final n = normalizeSearch(p.name);
      final dup = out.any((o) {
        final d = haversine(o.location, p.location);
        // Same name nearby is the same place (an airport or campus can be 3 km across).
        return d < 20 || (d < 3000 && normalizeSearch(o.name) == n);
      });
      if (!dup) out.add(p);
    }
    return out;
  }
}
