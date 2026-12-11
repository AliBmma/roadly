import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../utils/geo.dart';

class Place {
  final String name;
  final String address;
  final LatLng location;
  const Place(this.name, this.address, this.location);
}

/// Place search using Mapbox Search Box (POIs + addresses), falling back
/// to the Geocoding v6 API.
class SearchService {
  final http.Client _client;
  SearchService([http.Client? client]) : _client = client ?? http.Client();

  Future<List<Place>> search(String query, {LatLng? near}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final params = <String, String>{
      'q': q,
      'limit': '8',
      'language': AppConfig.language,
      'access_token': AppConfig.mapboxToken,
    };
    if (near != null) params['proximity'] = '${near.lng},${near.lat}';

    try {
      final res = await _get('/search/searchbox/v1/forward', params);
      if (res.isNotEmpty) return res;
    } catch (_) {
      // fall through to geocoding
    }
    return _get('/search/geocode/v6/forward', params);
  }

  Future<Place?> reverse(LatLng p) async {
    try {
      final res = await _get('/search/geocode/v6/reverse', {
        'longitude': p.lng.toString(),
        'latitude': p.lat.toString(),
        'limit': '1',
        'language': AppConfig.language,
        'access_token': AppConfig.mapboxToken,
      });
      if (res.isEmpty) return null;
      return Place(res.first.name, res.first.address, p);
    } catch (_) {
      return null;
    }
  }

  Future<List<Place>> _get(String path, Map<String, String> params) async {
    final uri = Uri.https('api.mapbox.com', path, params);
    final res = await _client.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('Search error ${res.statusCode}');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final features = (body['features'] as List? ?? const []);
    final out = <Place>[];
    for (final f in features) {
      final fm = (f as Map).cast<String, dynamic>();
      final geom = fm['geometry'] as Map?;
      final coords = geom?['coordinates'] as List?;
      if (coords == null || coords.length < 2) continue;
      final props = (fm['properties'] as Map?)?.cast<String, dynamic>() ?? {};
      final name = (props['name'] ?? props['full_address'] ?? '').toString();
      final address =
          (props['full_address'] ?? props['place_formatted'] ?? '').toString();
      out.add(Place(
        name,
        address,
        LatLng((coords[1] as num).toDouble(), (coords[0] as num).toDouble()),
      ));
    }
    return out;
  }
}
