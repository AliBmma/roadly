import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum MapTheme { auto, day, dusk, night }

/// User settings, saved on the phone. Listen to [AppSettings.changes]
/// to react when something is changed in the Settings screen.
class AppSettings {
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  // Map
  static MapTheme theme = MapTheme.auto;
  static bool buildings3d = true;
  static double buildingScale = 1.8; // taller buildings (1.0 = real data)
  static bool poiLabels = true;
  static double driveTilt = 60; // degrees, 30-70
  static bool autoZoom = true; // zoom out at higher speeds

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
      poiLabels = p.getBool('${_p}poi') ?? true;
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
      await p.setBool('${_p}poi', poiLabels);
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
