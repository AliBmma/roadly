import '../utils/geo.dart';

class VoiceInstruction {
  /// Speak when the distance left in the step drops below this (meters).
  final double distanceAlongGeometry;
  final String announcement;
  const VoiceInstruction(this.distanceAlongGeometry, this.announcement);
}

/// One lane at a junction: which ways it goes and whether to use it.
class LaneInfo {
  final List<String> directions; // 'straight', 'right', 'slight left', ...
  final bool active; // a lane you should be in
  final String? activeDirection;
  const LaneInfo(this.directions, this.active, [this.activeDirection]);
}

class BannerInstruction {
  final double distanceAlongGeometry;
  final String text;
  final String? type;
  final String? modifier;
  final String? secondaryText;
  final List<LaneInfo> lanes;
  const BannerInstruction({
    this.lanes = const [],
    required this.distanceAlongGeometry,
    required this.text,
    this.type,
    this.modifier,
    this.secondaryText,
  });
}

class NavStep {
  final double distance; // meters
  final double duration; // seconds
  final String name; // road name
  final String instruction;
  final String maneuverType;
  final String? maneuverModifier;
  final List<LatLng> geometry;
  final List<VoiceInstruction> voice;
  final List<BannerInstruction> banners;

  /// Index of this step's first coordinate inside [NavRoute.coordinates].
  int startIndex = 0;

  /// Lanes at this step's maneuver (the junction you arrive at).
  List<LaneInfo> approachLanes = const [];

  /// Every point in this step where the lane count is known.
  List<(LatLng, int)> laneSites = const [];

  NavStep({
    required this.distance,
    required this.duration,
    required this.name,
    required this.instruction,
    required this.maneuverType,
    required this.maneuverModifier,
    required this.geometry,
    required this.voice,
    required this.banners,
  });
}

/// Traffic level per geometry segment, from Mapbox `congestion` annotation.
enum Congestion { unknown, low, moderate, heavy, severe }

Congestion congestionFrom(String? s) {
  switch (s) {
    case 'low':
      return Congestion.low;
    case 'moderate':
      return Congestion.moderate;
    case 'heavy':
      return Congestion.heavy;
    case 'severe':
      return Congestion.severe;
    default:
      return Congestion.unknown;
  }
}

class NavRoute {
  final double distance; // meters
  final double duration; // seconds (traffic-aware)
  final List<LatLng> coordinates;
  final List<NavStep> steps;
  final List<Congestion> congestion; // per segment (coordinates.length - 1)
  final List<double?> maxSpeedKmh; // per segment, null = unknown
  final String summary;

  /// Cumulative distance (meters) at each coordinate.
  late final List<double> cumulative;

  NavRoute({
    required this.distance,
    required this.duration,
    required this.coordinates,
    required this.steps,
    required this.congestion,
    required this.maxSpeedKmh,
    required this.summary,
  }) {
    final cum = List<double>.filled(coordinates.length, 0);
    for (var i = 1; i < coordinates.length; i++) {
      cum[i] = cum[i - 1] + haversine(coordinates[i - 1], coordinates[i]);
    }
    cumulative = cum;
    _indexSteps();
  }

  double get geometryLength => cumulative.isEmpty ? 0 : cumulative.last;

  LatLng get destination => coordinates.last;

  /// Finds where each step starts inside the full route geometry.
  void _indexSteps() {
    var searchFrom = 0;
    for (final step in steps) {
      if (step.geometry.isEmpty) {
        step.startIndex = searchFrom;
        continue;
      }
      final first = step.geometry.first;
      var found = -1;
      for (var i = searchFrom; i < coordinates.length; i++) {
        final c = coordinates[i];
        if ((c.lat - first.lat).abs() < 1e-6 && (c.lng - first.lng).abs() < 1e-6) {
          found = i;
          break;
        }
      }
      if (found == -1) {
        // Fall back to the closest coordinate.
        var best = double.infinity;
        for (var i = searchFrom; i < coordinates.length; i++) {
          final d = haversine(coordinates[i], first);
          if (d < best) {
            best = d;
            found = i;
          }
        }
      }
      step.startIndex = found < 0 ? searchFrom : found;
      searchFrom = step.startIndex;
    }
  }
}
