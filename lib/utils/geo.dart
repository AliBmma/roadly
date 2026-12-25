import 'dart:math' as math;

/// Simple lat/lng pair independent of any map SDK.
class LatLng {
  final double lat;
  final double lng;
  const LatLng(this.lat, this.lng);

  @override
  String toString() => '($lat, $lng)';
}

const _earthRadius = 6371000.0;

double _rad(double d) => d * math.pi / 180.0;
double _deg(double r) => r * 180.0 / math.pi;

/// Great-circle distance in meters.
double haversine(LatLng a, LatLng b) {
  final dLat = _rad(b.lat - a.lat);
  final dLng = _rad(b.lng - a.lng);
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(a.lat)) *
          math.cos(_rad(b.lat)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * _earthRadius * math.asin(math.min(1.0, math.sqrt(h)));
}

/// Initial bearing from a to b in degrees (0..360).
double bearing(LatLng a, LatLng b) {
  final y = math.sin(_rad(b.lng - a.lng)) * math.cos(_rad(b.lat));
  final x = math.cos(_rad(a.lat)) * math.sin(_rad(b.lat)) -
      math.sin(_rad(a.lat)) * math.cos(_rad(b.lat)) * math.cos(_rad(b.lng - a.lng));
  return (_deg(math.atan2(y, x)) + 360) % 360;
}

/// Result of projecting a point onto a polyline segment.
class SegmentProjection {
  final LatLng point; // closest point on the segment
  final double t; // 0..1 position along the segment
  final double distance; // meters from the query point to [point]
  const SegmentProjection(this.point, this.t, this.distance);
}

/// Projects [p] onto segment a-b using a local equirectangular approximation
/// (accurate enough for the short segments of a road geometry).
SegmentProjection projectOnSegment(LatLng p, LatLng a, LatLng b) {
  final cosLat = math.cos(_rad(p.lat));
  final ax = a.lng * cosLat, ay = a.lat;
  final bx = b.lng * cosLat, by = b.lat;
  final px = p.lng * cosLat, py = p.lat;
  final dx = bx - ax, dy = by - ay;
  final len2 = dx * dx + dy * dy;
  double t = 0;
  if (len2 > 0) {
    t = ((px - ax) * dx + (py - ay) * dy) / len2;
    t = t.clamp(0.0, 1.0).toDouble();
  }
  final proj = LatLng(a.lat + (b.lat - a.lat) * t, a.lng + (b.lng - a.lng) * t);
  return SegmentProjection(proj, t, haversine(p, proj));
}

/// Moves [p] by [meters] in the direction [bearingDeg] (0 = north).
LatLng offsetPoint(LatLng p, double bearingDeg, double meters) {
  final b = _rad(bearingDeg);
  final dLat = meters * math.cos(b) / 111320.0;
  final dLng = meters * math.sin(b) / (111320.0 * math.cos(_rad(p.lat)));
  return LatLng(p.lat + dLat, p.lng + dLng);
}
