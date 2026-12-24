import 'package:flutter/services.dart';

import '../l10n.dart';
import '../utils/geo.dart';

/// Sends the live trip to the native Android Auto screen
/// (see android_overlay/.../car/). Safe to call when no car is connected.
class CarBridge {
  static const _channel = MethodChannel('taiz/car');

  /// Called when the driver taps "Stop" on the car screen.
  static void Function()? onStopFromCar;

  static void init() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stop') onStopFromCar?.call();
      return null;
    });
  }

  static Future<void> _call(String method, [Object? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } catch (_) {
      // Not on Android / channel missing: ignore.
    }
  }

  static void route(List<LatLng> points) {
    final flat = <double>[];
    for (final p in points) {
      flat
        ..add(p.lng)
        ..add(p.lat);
    }
    _call('route', flat);
  }

  static void update({
    required bool active,
    required double lat,
    required double lng,
    double bearing = 0,
    String instruction = '',
    double distanceToTurn = 0,
    String maneuverType = '',
    String modifier = '',
    double distanceLeft = 0,
    double secondsLeft = 0,
  }) {
    _call('update', <String, Object>{
      'active': active,
      'lat': lat,
      'lng': lng,
      'bearing': bearing,
      'instruction': instruction,
      'distanceToTurn': distanceToTurn,
      'maneuverType': maneuverType,
      'modifier': modifier,
      'distanceLeft': distanceLeft,
      'secondsLeft': secondsLeft,
      'lang': L10n.code,
    });
  }

  static void stop() => _call('stop');
}
