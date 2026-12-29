import 'dart:math' as math;

import '../config.dart';
import '../models/nav_route.dart';
import '../utils/geo.dart';

/// Snapshot of where the driver is along the active route.
class NavProgress {
  final LatLng snapped;
  final double distanceFromRoute;
  final double distanceAlong;
  final double distanceRemaining;
  final double durationRemaining;
  final int stepIndex;
  final double distanceToManeuver;
  final BannerInstruction? banner;
  final NavStep? nextStep;
  final double? speedLimitKmh;
  /// Direction of the road segment we are on (degrees, 0 = north).
  final double segmentBearing;
  final bool offRoute;
  /// Driving against the route direction (e.g. the wrong way).
  final bool wrongWay;
  final bool arrived;

  const NavProgress({
    required this.snapped,
    required this.distanceFromRoute,
    required this.distanceAlong,
    required this.distanceRemaining,
    required this.durationRemaining,
    required this.stepIndex,
    required this.distanceToManeuver,
    required this.banner,
    required this.nextStep,
    required this.speedLimitKmh,
    this.segmentBearing = 0,
    required this.offRoute,
    this.wrongWay = false,
    required this.arrived,
  });
}

/// Pure-Dart route follower: map-matches GPS fixes onto the route,
/// tracks the current step, fires voice prompts, and detects
/// off-route / arrival. Has no Flutter or SDK dependencies so it is easy
/// to test.
class NavigationEngine {
  NavRoute route;
  int _segment = 0;
  int _offRouteHits = 0;
  double _lastOffDistance = 0;
  int _wrongWayHits = 0;
  final Set<String> _spoken = {};

  /// Called with text to speak.
  final void Function(String text) onSpeak;

  NavigationEngine(this.route, {required this.onSpeak});

  void replaceRoute(NavRoute r) {
    route = r;
    _segment = 0;
    _offRouteHits = 0;
    _spoken.clear();
  }

  NavProgress update(LatLng position,
      {double accuracy = 10, double speed = 0, double heading = -1}) {
    final coords = route.coordinates;
    if (coords.length < 2) {
      return NavProgress(
        snapped: position,
        distanceFromRoute: 0,
        distanceAlong: 0,
        distanceRemaining: 0,
        durationRemaining: 0,
        stepIndex: 0,
        distanceToManeuver: 0,
        banner: null,
        nextStep: null,
        speedLimitKmh: null,
        offRoute: false,
        arrived: true,
      );
    }

    // 1. Map-match: search a window around the last known segment.
    final from = math.max(0, _segment - 3);
    final to = math.min(coords.length - 2, _segment + 80);
    var bestSeg = _segment;
    SegmentProjection? best;
    for (var i = from; i <= to; i++) {
      final p = projectOnSegment(position, coords[i], coords[i + 1]);
      if (best == null || p.distance < best.distance) {
        best = p;
        bestSeg = i;
      }
    }
    // If we are far from the window (e.g. GPS jump at start), search all.
    if (best == null || best.distance > 150) {
      for (var i = 0; i < coords.length - 1; i++) {
        final p = projectOnSegment(position, coords[i], coords[i + 1]);
        if (best == null || p.distance < best.distance) {
          best = p;
          bestSeg = i;
        }
      }
    }
    final proj = best!;
    _segment = bestSeg;

    final segLen = route.cumulative[bestSeg + 1] - route.cumulative[bestSeg];
    final along = route.cumulative[bestSeg] + segLen * proj.t;
    final total = route.geometryLength;
    final remaining = math.max(0.0, total - along);

    // 2. Off-route detection — fast, so a different road is noticed quickly:
    //  • 2 fixes in a row clearly away from the route, or
    //  • driving in a different direction than the route (took another
    //    branch at a fork / exit) while already drifting away from it.
    final threshold = math.max(AppConfig.offRouteMeters, accuracy * 1.2);
    final segB = bearing(coords[bestSeg], coords[bestSeg + 1]);
    final diverging = speed > 4 &&
        heading >= 0 &&
        proj.distance > 12 &&
        ((heading - segB + 540) % 360 - 180).abs() > 30 &&
        proj.distance > _lastOffDistance;
    _lastOffDistance = proj.distance;
    if (proj.distance > threshold || diverging) {
      _offRouteHits++;
    } else {
      _offRouteHits = 0;
    }
    final offRoute = _offRouteHits >= 2;

    // Wrong way: moving clearly against the direction of the route.
    final segBearing = bearing(coords[bestSeg], coords[bestSeg + 1]);
    if (speed > 3 && heading >= 0 && proj.distance < threshold) {
      final diff = ((heading - segBearing + 540) % 360 - 180).abs();
      _wrongWayHits = diff > 135 ? _wrongWayHits + 1 : 0;
    } else if (speed > 3) {
      _wrongWayHits = 0;
    }
    final wrongWay = _wrongWayHits >= 3;

    // 3. Current step = last step whose start is behind us.
    final steps = route.steps;
    var stepIdx = 0;
    for (var i = 0; i < steps.length; i++) {
      if (route.cumulative[steps[i].startIndex] <= along + 1) {
        stepIdx = i;
      } else {
        break;
      }
    }
    final stepEnd = stepIdx + 1 < steps.length
        ? route.cumulative[steps[stepIdx + 1].startIndex]
        : total;
    final distToManeuver = math.max(0.0, stepEnd - along);

    // 4. Banner: the one whose trigger distance we've passed.
    BannerInstruction? banner;
    if (steps.isNotEmpty) {
      for (final b in steps[stepIdx].banners) {
        if (distToManeuver <= b.distanceAlongGeometry + 1 || banner == null) {
          banner = b;
        }
      }
    }

    // 5. Voice prompts (speak only the most relevant pending one).
    if (!offRoute && steps.isNotEmpty) {
      String? toSay;
      final voice = steps[stepIdx].voice;
      for (var v = 0; v < voice.length; v++) {
        final key = '$stepIdx:$v';
        if (_spoken.contains(key)) continue;
        if (distToManeuver <= voice[v].distanceAlongGeometry + 2) {
          _spoken.add(key);
          toSay = voice[v].announcement;
        }
      }
      if (toSay != null) onSpeak(toSay);
    }

    // 6. Time remaining, based on per-step traffic durations.
    var duration = 0.0;
    if (steps.isNotEmpty) {
      final stepStart = route.cumulative[steps[stepIdx].startIndex];
      final stepLen = math.max(1.0, stepEnd - stepStart);
      duration += steps[stepIdx].duration * (distToManeuver / stepLen);
      for (var i = stepIdx + 1; i < steps.length; i++) {
        duration += steps[i].duration;
      }
    } else {
      duration = route.duration * (remaining / math.max(1.0, total));
    }

    final limit = bestSeg < route.maxSpeedKmh.length
        ? route.maxSpeedKmh[bestSeg]
        : null;

    return NavProgress(
      snapped: proj.point,
      distanceFromRoute: proj.distance,
      distanceAlong: along,
      distanceRemaining: remaining,
      durationRemaining: duration,
      stepIndex: stepIdx,
      distanceToManeuver: distToManeuver,
      banner: banner,
      nextStep: stepIdx + 1 < steps.length ? steps[stepIdx + 1] : null,
      speedLimitKmh: limit,
      segmentBearing: segBearing,
      offRoute: offRoute,
      wrongWay: wrongWay,
      arrived: remaining < 25,
    );
  }

  /// Point on the route [along] meters from the start, with the road
  /// direction there. Used to place the car exactly on the road.
  (LatLng, double) pointAlong(double along) {
    final coords = route.coordinates;
    final cum = route.cumulative;
    if (coords.length < 2) return (coords.isEmpty ? const LatLng(0, 0) : coords.first, 0);
    final a = along.clamp(0.0, cum.last).toDouble();
    var i = math.max(0, math.min(_segment, coords.length - 2));
    while (i < coords.length - 2 && cum[i + 1] < a) {
      i++;
    }
    while (i > 0 && cum[i] > a) {
      i--;
    }
    final segLen = cum[i + 1] - cum[i];
    final t = segLen <= 0 ? 0.0 : ((a - cum[i]) / segLen).clamp(0.0, 1.0);
    final p0 = coords[i], p1 = coords[i + 1];
    final pt = LatLng(p0.lat + (p1.lat - p0.lat) * t, p0.lng + (p1.lng - p0.lng) * t);
    return (pt, bearing(p0, p1));
  }

  /// Distance along the route to a point, or null if the point isn't
  /// within [corridor] meters of the route ahead of [fromAlong].
  double? distanceAheadTo(LatLng p, double fromAlong, {double corridor = 40}) {
    final coords = route.coordinates;
    double? bestAlong;
    var bestDist = corridor;
    for (var i = math.max(0, _segment); i < coords.length - 1; i++) {
      final segStart = route.cumulative[i];
      if (segStart - fromAlong > AppConfig.reportAlertMeters * 1.5) break;
      final proj = projectOnSegment(p, coords[i], coords[i + 1]);
      if (proj.distance < bestDist) {
        bestDist = proj.distance;
        final segLen = route.cumulative[i + 1] - segStart;
        bestAlong = segStart + segLen * proj.t;
      }
    }
    if (bestAlong == null || bestAlong < fromAlong) return null;
    return bestAlong - fromAlong;
  }
}
