import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../settings.dart';
import '../models/nav_route.dart';
import '../utils/geo.dart';

class DirectionsException implements Exception {
  final String message;
  DirectionsException(this.message);
  @override
  String toString() => message;
}

/// Wraps the Mapbox Directions API using the traffic-aware
/// `driving-traffic` profile (live + historical traffic).
class DirectionsService {
  final http.Client _client;
  DirectionsService([http.Client? client]) : _client = client ?? http.Client();

  Future<List<NavRoute>> route({
    required LatLng origin,
    required LatLng destination,
    double? headingDegrees,
    bool alternatives = true,
  }) async {
    final coords =
        '${origin.lng},${origin.lat};${destination.lng},${destination.lat}';
    final params = <String, String>{
      'alternatives': alternatives.toString(),
      'geometries': 'geojson',
      'overview': 'full',
      'steps': 'true',
      'voice_instructions': 'true',
      'banner_instructions': 'true',
      'voice_units': 'metric',
      'language': AppConfig.language,
      'annotations': 'congestion,maxspeed',
      'access_token': AppConfig.mapboxToken,
    };
    final exclude = [
      if (AppSettings.avoidTolls) 'toll',
      if (AppSettings.avoidHighways) 'motorway',
    ];
    if (exclude.isNotEmpty) params['exclude'] = exclude.join(',');
    // Tell the router which way we are driving so it doesn't send us
    // into an instant U-turn when rerouting.
    if (headingDegrees != null && headingDegrees >= 0) {
      params['bearings'] = '${headingDegrees.round() % 360},45;';
    }
    final uri = Uri.https(
      'api.mapbox.com',
      '/directions/v5/mapbox/driving-traffic/$coords',
      params,
    );
    final res = await _client.get(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw DirectionsException('Directions error ${res.statusCode}: ${res.body}');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (body['code'] != 'Ok') {
      throw DirectionsException(
          (body['message'] ?? body['code'] ?? 'No route found').toString());
    }
    final routes = (body['routes'] as List).cast<Map<String, dynamic>>();
    return routes.map(_parseRoute).toList();
  }

  NavRoute _parseRoute(Map<String, dynamic> r) {
    final coords = _coords(r['geometry']);
    final legs = (r['legs'] as List).cast<Map<String, dynamic>>();
    final steps = <NavStep>[];
    final congestion = <Congestion>[];
    final maxSpeed = <double?>[];
    final summaries = <String>[];

    for (final leg in legs) {
      if ((leg['summary'] ?? '').toString().isNotEmpty) {
        summaries.add(leg['summary'].toString());
      }
      for (final s in (leg['steps'] as List).cast<Map<String, dynamic>>()) {
        steps.add(_parseStep(s));
      }
      final ann = leg['annotation'] as Map<String, dynamic>?;
      if (ann != null) {
        for (final c in (ann['congestion'] as List? ?? const [])) {
          congestion.add(congestionFrom(c?.toString()));
        }
        for (final m in (ann['maxspeed'] as List? ?? const [])) {
          maxSpeed.add(_speedKmh(m));
        }
      }
    }

    return NavRoute(
      distance: (r['distance'] as num).toDouble(),
      duration: (r['duration'] as num).toDouble(),
      coordinates: coords,
      steps: steps,
      congestion: congestion,
      maxSpeedKmh: maxSpeed,
      summary: summaries.join(', '),
    );
  }

  NavStep _parseStep(Map<String, dynamic> s) {
    final m = (s['maneuver'] as Map).cast<String, dynamic>();
    final voice = <VoiceInstruction>[];
    for (final v in (s['voiceInstructions'] as List? ?? const [])) {
      final vm = (v as Map).cast<String, dynamic>();
      voice.add(VoiceInstruction(
        (vm['distanceAlongGeometry'] as num).toDouble(),
        vm['announcement'].toString(),
      ));
    }
    final banners = <BannerInstruction>[];
    for (final b in (s['bannerInstructions'] as List? ?? const [])) {
      final bm = (b as Map).cast<String, dynamic>();
      final primary = (bm['primary'] as Map).cast<String, dynamic>();
      final secondary = bm['secondary'] as Map?;
      final lanes = <LaneInfo>[];
      final sub = bm['sub'] as Map?;
      for (final c in (sub?['components'] as List? ?? const [])) {
        final cm = (c as Map);
        if (cm['type'] != 'lane') continue;
        lanes.add(LaneInfo(
          [for (final d in (cm['directions'] as List? ?? const [])) d.toString()],
          cm['active'] == true,
          cm['active_direction']?.toString(),
        ));
      }
      banners.add(BannerInstruction(
        lanes: lanes,
        distanceAlongGeometry: (bm['distanceAlongGeometry'] as num).toDouble(),
        text: (primary['text'] ?? '').toString(),
        type: primary['type']?.toString(),
        modifier: primary['modifier']?.toString(),
        secondaryText: secondary?['text']?.toString(),
      ));
    }
    final sites = <(LatLng, int)>[];
    for (final it in (s['intersections'] as List? ?? const [])) {
      final im = it as Map;
      final lanes = im['lanes'] as List?;
      final loc = im['location'] as List?;
      if (lanes == null || lanes.isEmpty || loc == null) continue;
      sites.add((
        LatLng((loc[1] as num).toDouble(), (loc[0] as num).toDouble()),
        lanes.length
      ));
    }
    final approach = <LaneInfo>[];
    final inters = s['intersections'] as List?;
    if (inters != null && inters.isNotEmpty) {
      for (final l in ((inters.first as Map)['lanes'] as List? ?? const [])) {
        final lm = l as Map;
        approach.add(LaneInfo(
          [for (final d in (lm['indications'] as List? ?? const [])) d.toString()],
          lm['valid'] == true,
          lm['valid_indication']?.toString(),
        ));
      }
    }
    return NavStep(
      distance: (s['distance'] as num).toDouble(),
      duration: (s['duration'] as num).toDouble(),
      name: (s['name'] ?? '').toString(),
      instruction: (m['instruction'] ?? '').toString(),
      maneuverType: (m['type'] ?? '').toString(),
      maneuverModifier: m['modifier']?.toString(),
      geometry: _coords(s['geometry']),
      voice: voice,
      banners: banners,
    )
      ..approachLanes = approach
      ..laneSites = sites;
  }

  static List<LatLng> _coords(dynamic geometry) {
    final list = ((geometry as Map)['coordinates'] as List);
    return list.map((c) {
      final p = c as List;
      return LatLng((p[1] as num).toDouble(), (p[0] as num).toDouble());
    }).toList();
  }

  static double? _speedKmh(dynamic m) {
    if (m is! Map) return null;
    final speed = m['speed'];
    if (speed is! num) return null;
    final unit = (m['unit'] ?? 'km/h').toString();
    return unit == 'mph' ? speed.toDouble() * 1.609344 : speed.toDouble();
  }
}
