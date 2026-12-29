import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum MapTheme { auto, day, dusk, night }

/// Marker for "me" while driving.
enum Vehicle { arrow, car }

/// Route line colours offered when starting a trip.
const routeColors = <int>[
  0xFF2F80ED, // blue
  0xFF8E44EC, // purple
  0xFF19B36B, // green
  0xFFFF8A00, // orange
  0xFFE8336B, // pink
  0xFF00B8D9, // cyan
];

/// User settings, saved on the phone. Listen to [AppSettings.changes]
/// to react when something is changed in the Settings screen.
class AppSettings {
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  // Map
  static MapTheme theme = MapTheme.auto;
  static bool buildings3d = true;
  static double buildingScale = 1.8; // taller buildings (1.0 = real data)
  static int routeColor = 0xFF2F80ED;
  static Vehicle vehicle = Vehicle.arrow;
  static double carSize = 1.0; // 3D car size multiplier (0.5x - 2.5x)
  static bool poiLabels = true;
  static bool traffic = false; // live traffic colours; always off when the app opens
  static double driveTilt = 60; // degrees, 30-70
  static bool autoZoom = true; // zoom out at higher speeds
  static String tripLook = 'night'; // map lighting during trips: night/dusk/day
  static bool tripFlat = false; // 2D (top-down) view during trips

  // Voice & alerts
  static bool voice = true;
  static bool reportAlerts = true;
  static bool speedWarning = true;
  static int speedTolerance = 5; // km/h above the limit before warning

  // Route
  static bool avoidTolls = false;
  static bool avoidHighways = false;

  // Position
  static double laneOffset = 3.5; // meters right of the road centre

  static const _p = 'set_';

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      theme = MapTheme.values[(p.getInt('${_p}theme') ?? 0).clamp(0, 3)];
      buildings3d = p.getBool('${_p}b3d') ?? true;
      buildingScale = p.getDouble('${_p}bscale') ?? 1.8;
      routeColor = p.getInt('${_p}rcolor') ?? 0xFF2F80ED;
      carSize = p.getDouble('${_p}carsize') ?? 1.0;
      tripLook = p.getString('${_p}triplook') ?? 'night';
      tripFlat = p.getBool('${_p}tripflat') ?? false;
      vehicle = (p.getString('${_p}vehicle') ?? 'arrow') == 'car' ? Vehicle.car : Vehicle.arrow;
      poiLabels = p.getBool('${_p}poi') ?? true;
      traffic = false; // start every session with traffic hidden
      driveTilt = p.getDouble('${_p}tilt') ?? 60;
      autoZoom = p.getBool('${_p}autozoom') ?? true;
      voice = p.getBool('${_p}voice') ?? true;
      reportAlerts = p.getBool('${_p}reports') ?? true;
      speedWarning = p.getBool('${_p}speedwarn') ?? true;
      speedTolerance = p.getInt('${_p}speedtol') ?? 5;
      avoidTolls = p.getBool('${_p}tolls') ?? false;
      avoidHighways = p.getBool('${_p}highways') ?? false;
      laneOffset = p.getDouble('${_p}lane') ?? 3.5;
    } catch (_) {}
  }

  static Future<void> save() async {
    changes.value++;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('${_p}theme', theme.index);
      await p.setBool('${_p}b3d', buildings3d);
      await p.setDouble('${_p}bscale', buildingScale);
      await p.setInt('${_p}rcolor', routeColor);
      await p.setDouble('${_p}carsize', carSize);
      await p.setString('${_p}triplook', tripLook);
      await p.setBool('${_p}tripflat', tripFlat);
      await p.setString('${_p}vehicle', vehicle.name);
      await p.setBool('${_p}poi', poiLabels);
      await p.setBool('${_p}traffic', traffic);
      await p.setDouble('${_p}tilt', driveTilt);
      await p.setBool('${_p}autozoom', autoZoom);
      await p.setBool('${_p}voice', voice);
      await p.setBool('${_p}reports', reportAlerts);
      await p.setBool('${_p}speedwarn', speedWarning);
      await p.setInt('${_p}speedtol', speedTolerance);
      await p.setBool('${_p}tolls', avoidTolls);
      await p.setBool('${_p}highways', avoidHighways);
      await p.setDouble('${_p}lane', laneOffset);
    } catch (_) {}
  }

  /// Mapbox Standard "lightPreset" for the chosen theme and time of day.
  static String lightPreset(DateTime now) {
    switch (theme) {
      case MapTheme.day:
        return 'day';
      case MapTheme.dusk:
        return 'dusk';
      case MapTheme.night:
        return 'night';
      case MapTheme.auto:
        final h = now.hour;
        if (h >= 19 || h < 5) return 'night';
        if (h >= 17 || h < 6) return 'dusk';
        return 'day';
    }
  }
}
