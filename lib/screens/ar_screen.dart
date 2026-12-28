import 'dart:math' as math;

import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n.dart';
import '../utils/format.dart';
import '../widgets/nav_widgets.dart';

/// What the AR view shows; updated by the map screen on every GPS fix.
class ArInfo {
  final double speedKmh;
  final double? limitKmh;
  final int tolerance;
  final double distanceToManeuver;
  final String instruction;
  final String street;
  final String? type;
  final String? modifier;
  final double distanceLeft;
  final double durationLeft;

  /// Route ahead in local meters (east/north) from [origin] at the GPS fix,
  /// with the distance along the route of each sample.
  final List<double> routeE, routeN, routeAlong;
  final double alongAtFix;
  final double maneuverAlong;
  final double speedMs;
  final DateTime? fixTime;

  bool get hasGeo => routeAlong.length > 2 && fixTime != null;

  const ArInfo({
    this.routeE = const [],
    this.routeN = const [],
    this.routeAlong = const [],
    this.alongAtFix = 0,
    this.maneuverAlong = 0,
    this.speedMs = 0,
    this.fixTime,
    this.speedKmh = 0,
    this.limitKmh,
    this.tolerance = 999,
    this.distanceToManeuver = 0,
    this.instruction = '',
    this.street = '',
    this.type,
    this.modifier,
    this.distanceLeft = 0,
    this.durationLeft = 0,
  });
}

/// Live camera with the driving direction, distance and speed drawn on top.
/// Put the phone in its stand facing the road.
class ArScreen extends StatefulWidget {
  final ValueNotifier<ArInfo> info;
  const ArScreen({super.key, required this.info});

  @override
  State<ArScreen> createState() => _ArScreenState();
}

class _ArScreenState extends State<ArScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  CameraController? _cam;
  String? _error;

  // Phone tilt from gravity (low-pass filtered accelerometer).
  double _gx = 0, _gy = 9.8, _gz = 0;
  StreamSubscription<AccelerometerEvent>? _acc;
  late final Ticker _ticker;
  Duration _now = Duration.zero;

  // Calibration (saved): camera field of view, heading and height.
  double _fov = 52; // degrees across the screen width
  double _yaw = 0; // degrees, if the stand isn't straight
  double _height = 1.3; // camera height above the road (m)

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
    _acc = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval)
        .listen((e) {
      const k = 0.06; // ignore braking/bumps, keep gravity
      _gx += (e.x - _gx) * k;
      _gy += (e.y - _gy) * k;
      _gz += (e.z - _gz) * k;
    });
    _ticker = createTicker((d) => setState(() => _now = d))..start();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        _fov = p.getDouble('ar.fov') ?? 52;
        _yaw = p.getDouble('ar.yaw') ?? 0;
        _height = p.getDouble('ar.height') ?? 1.3;
      });
    });
  }

  Future<void> _saveCalib() async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble('ar.fov', _fov);
    await p.setDouble('ar.yaw', _yaw);
    await p.setDouble('ar.height', _height);
  }

  void _calibrate() {
    showModalBottomSheet(
      context: context,
      backgroundColor: kNavPanel,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          Widget slider(String label, double v, double min, double max,
                  String unit, void Function(double) on) =>
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  SizedBox(
                      width: 110,
                      child: Text(label,
                          style: const TextStyle(color: Colors.white))),
                  Expanded(
                    child: Slider(
                        value: v.clamp(min, max).toDouble(),
                        min: min,
                        max: max,
                        onChanged: (x) {
                          set(() => on(x));
                          setState(() {});
                        },
                        onChangeEnd: (_) => _saveCalib()),
                  ),
                  SizedBox(
                      width: 56,
                      child: Text('${v.toStringAsFixed(unit == 'm' ? 1 : 0)}$unit',
                          style: const TextStyle(color: Colors.white70))),
                ]),
              );
          return SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                    tr('اضبط حتى يقع الخط الأزرق على الشارع',
                        'Adjust until the blue line sits on the street'),
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 16)),
              ),
              slider(tr('اتجاه يمين/يسار', 'Left / right'), _yaw, -20, 20, '°',
                  (x) => _yaw = x),
              slider(tr('زاوية العدسة', 'Lens width'), _fov, 35, 80, '°',
                  (x) => _fov = x),
              slider(tr('ارتفاع الهاتف', 'Phone height'), _height, 0.8, 2.0,
                  'm', (x) => _height = x),
              const SizedBox(height: 10),
            ]),
          );
        },
      ),
    );
  }

  Future<void> _start() async {
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
          orElse: () => cams.first);
      final c = CameraController(back, ResolutionPreset.high,
          enableAudio: false);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _cam = c);
    } catch (e) {
      if (mounted) {
        setState(() => _error = tr(
            'تعذّر فتح الكاميرا. اسمح للتطبيق باستخدام الكاميرا من إعدادات الهاتف.',
            'Could not open the camera. Allow camera access in phone settings.'));
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _cam;
    if (state == AppLifecycleState.inactive && c != null) {
      _cam = null;
      c.dispose();
    } else if (state == AppLifecycleState.resumed && _cam == null) {
      _start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _acc?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _cam?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cam = _cam;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (cam != null && cam.value.isInitialized)
            FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: cam.value.previewSize?.height ?? 1080,
                height: cam.value.previewSize?.width ?? 1920,
                child: CameraPreview(cam),
              ),
            )
          else
            Center(
              child: _error == null
                  ? const CircularProgressIndicator(color: Colors.white)
                  : Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(_error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 18)),
                    ),
            ),
          ValueListenableBuilder<ArInfo>(
            valueListenable: widget.info,
            builder: (context, i, _) => Stack(children: [
              if (i.hasGeo)
                Positioned.fill(
                  child: CustomPaint(
                    painter: _GeoArPainter(
                      info: i,
                      tick: _now,
                      gx: _gx,
                      gy: _gy,
                      gz: _gz,
                      fovDeg: _fov,
                      yawDeg: _yaw,
                      height: _height,
                    ),
                  ),
                ),
              _Hud(info: i, drawGuide: !i.hasGeo),
            ]),
          ),
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.bottomEnd,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 140, right: 14, left: 14),
                child: Material(
                  color: kNavPanel,
                  shape: const CircleBorder(),
                  child: IconButton(
                    color: Colors.white,
                    tooltip: tr('ضبط الواقع المعزز', 'Calibrate AR'),
                    icon: const Icon(Icons.tune),
                    onPressed: _calibrate,
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Material(
                  color: kNavPanel,
                  shape: const CircleBorder(),
                  child: IconButton(
                    iconSize: 30,
                    color: Colors.white,
                    tooltip: tr('رجوع للخريطة', 'Back to map'),
                    icon: const Icon(Icons.map),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Hud extends StatelessWidget {
  final ArInfo info;
  final bool drawGuide;
  const _Hud({required this.info, this.drawGuide = true});

  @override
  Widget build(BuildContext context) {
    final over =
        info.limitKmh != null && info.speedKmh > info.limitKmh! + info.tolerance;
    final arrive = info.type == 'arrive';
    return Stack(
      children: [
        // Fallback guide when there is no route geometry yet.
        if (drawGuide)
        Positioned.fill(
          child: CustomPaint(
            painter: _RoadArrowPainter(
              modifier: arrive ? 'straight' : info.modifier,
              type: info.type,
              distance: info.distanceToManeuver,
            ),
          ),
        ),
        // Top: next maneuver.
        SafeArea(
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 84, 0),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 18, 12),
              decoration: BoxDecoration(
                color: kNavPanel,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: kNavBorder),
              ),
              child: Row(
                children: [
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Icon(maneuverIcon(info.type, info.modifier),
                        color: Colors.white, size: 56),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(formatDistance(info.distanceToManeuver),
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.w800)),
                        Text(info.instruction,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w600)),
                        if (info.street.isNotEmpty)
                          Text(info.street,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Color(0xFFB4BCD0), fontSize: 15)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Bottom: speed + time/distance left.
        Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      color: kNavPanel,
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: over ? const Color(0xFFFF4757) : kNavBorder,
                          width: over ? 4 : 1.5),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('${info.speedKmh.round()}',
                            style: TextStyle(
                                color: over
                                    ? const Color(0xFFFF4757)
                                    : Colors.white,
                                fontSize: 42,
                                height: 1,
                                fontWeight: FontWeight.w900)),
                        Text(tr('كم/س', 'km/h'),
                            style: const TextStyle(
                                color: Color(0xFFB4BCD0), fontSize: 14)),
                      ],
                    ),
                  ),
                  if (info.limitKmh != null) ...[
                    const SizedBox(width: 10),
                    Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.red, width: 6),
                      ),
                      alignment: Alignment.center,
                      child: Text('${info.limitKmh!.round()}',
                          style: const TextStyle(
                              fontSize: 22, fontWeight: FontWeight.w900)),
                    ),
                  ],
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: kNavPanel,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(formatDuration(info.durationLeft),
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w800)),
                        Text(formatDistance(info.distanceLeft),
                            style: const TextStyle(
                                color: Color(0xFFB4BCD0), fontSize: 15)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Glowing chevron path in perspective on the road: straight ahead, bending
/// toward the turn as the junction gets closer.
class _RoadArrowPainter extends CustomPainter {
  final String? modifier;
  final String? type;
  final double distance;
  _RoadArrowPainter({this.modifier, this.type, required this.distance});

  double get _turn {
    final m = modifier ?? 'straight';
    var t = 0.0;
    if (m.contains('right')) t = 1;
    if (m.contains('left')) t = -1;
    if (m.contains('slight')) t *= 0.5;
    if (m.contains('sharp')) t *= 1.3;
    if (m == 'uturn') t = -1.4;
    return t;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // Bend grows from 0 (far away) to full at the junction.
    final near = (1 - (distance / 250)).clamp(0.0, 1.0);
    final bend = _turn * near;
    final bottom = Offset(w / 2, h * 0.86);
    final horizon = h * 0.5;
    final mid = Offset(w / 2, horizon + (h * 0.86 - horizon) * 0.45);
    final end = Offset(w / 2 + bend * w * 0.42, horizon + 20 + near * 40 * (1 - bend.abs()));

    final path = Path()
      ..moveTo(bottom.dx, bottom.dy)
      ..quadraticBezierTo(mid.dx, mid.dy, end.dx, end.dy);

    const blue = Color(0xFF2F80ED);
    canvas.drawPath(
        path,
        Paint()
          ..color = blue.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 46
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14));
    canvas.drawPath(
        path,
        Paint()
          ..color = blue.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 18
          ..strokeCap = StrokeCap.round);

    // Chevrons along the path, smaller with distance (perspective).
    for (final metric in path.computeMetrics()) {
      final len = metric.length;
      for (var d = len * 0.12; d < len * 0.95; d += len / 6) {
        final tan = metric.getTangentForOffset(d);
        if (tan == null) continue;
        final scale = 1.0 - (d / len) * 0.6;
        _chevron(canvas, tan.position, tan.angle, 34 * scale);
      }
      final tip = metric.getTangentForOffset(len);
      if (tip != null) _chevron(canvas, tip.position, tip.angle, 30, filled: true);
    }
  }

  void _chevron(Canvas c, Offset p, double angle, double s, {bool filled = false}) {
    c.save();
    c.translate(p.dx, p.dy);
    // Path tangent angle points along travel; chevron drawn pointing up.
    c.rotate(-angle + math.pi / 2);
    final path = Path()
      ..moveTo(-s, s * 0.6)
      ..lineTo(0, -s * 0.6)
      ..lineTo(s, s * 0.6);
    if (filled) path.close();
    c.drawPath(
        path,
        Paint()
          ..color = Colors.white
          ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = s * 0.28
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
    c.restore();
  }

  @override
  bool shouldRepaint(_RoadArrowPainter old) =>
      old.modifier != modifier || old.distance != distance || old.type != type;
}


/// Projects the real route ahead onto the camera image: the blue path lies
/// on the street and bends exactly where the real junction is.
///
/// Camera position comes from the route (GPS-snapped, predicted between
/// fixes with the current speed); camera direction from the road heading;
/// camera tilt/roll from gravity (phone in its stand).
class _GeoArPainter extends CustomPainter {
  final ArInfo info;
  final Duration tick;
  final double gx, gy, gz, fovDeg, yawDeg, height;
  _GeoArPainter({
    required this.info,
    required this.tick,
    required this.gx,
    required this.gy,
    required this.gz,
    required this.fovDeg,
    required this.yawDeg,
    required this.height,
  });

  /// Point and heading on the sampled route at distance [a].
  (double, double, double) _at(double a) {
    final al = info.routeAlong, e = info.routeE, n = info.routeN;
    var i = 0;
    while (i < al.length - 2 && al[i + 1] < a) {
      i++;
    }
    final seg = al[i + 1] - al[i];
    final t = seg <= 0 ? 0.0 : ((a - al[i]) / seg).clamp(0.0, 1.0);
    final x = e[i] + (e[i + 1] - e[i]) * t;
    final y = n[i] + (n[i + 1] - n[i]) * t;
    return (x, y, math.atan2(e[i + 1] - e[i], n[i + 1] - n[i]));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // Where the car is now: last fix + distance driven since (max 3 s).
    final dt = (DateTime.now().difference(info.fixTime!).inMilliseconds / 1000.0)
        .clamp(0.0, 3.0);
    final along = info.alongAtFix + info.speedMs * dt;
    final (cx, cy, _) = _at(along);
    // Look along the road a few meters ahead (smoother than the segment).
    final (ax, ay, _) = _at(along + 12);
    final psi = math.atan2(ax - cx, ay - cy) + yawDeg * math.pi / 180;

    // Phone tilt from gravity. Device axes: x right, y up, z out of screen;
    // the back camera looks along -z.
    final g = math.sqrt(gx * gx + gy * gy + gz * gz);
    if (g < 1) return;
    final elev = math.asin((-gz / g).clamp(-1.0, 1.0)); // camera pitch
    final roll = math.atan2(gx, gy);

    final sp = math.sin(psi), cp = math.cos(psi);
    final se = math.sin(elev), ce = math.cos(elev);
    // Camera basis in world (east, north, up).
    final f = [sp * ce, cp * ce, se];
    final r = [cp, -sp, 0.0];
    final u = [ -sp * se * 1.0, -cp * se, ce]; // r × f
    final focal = (w / 2) / math.tan(fovDeg * math.pi / 360);
    final cr = math.cos(roll), sr = math.sin(roll);
    final cxs = w / 2, cys = h / 2;

    Offset? project(double ex, double ny, double up) {
      final dx = ex - cx, dy = ny - cy, dz = up - height;
      final zc = dx * f[0] + dy * f[1] + dz * f[2];
      if (zc < 1.2) return null;
      final xc = dx * r[0] + dy * r[1] + dz * r[2];
      final yc = dx * u[0] + dy * u[1] + dz * u[2];
      final px = focal * xc / zc, py = -focal * yc / zc;
      // Undo the phone's roll so the road stays level.
      return Offset(cxs + px * cr - py * sr, cys + px * sr + py * cr);
    }

    // Ribbon on the road, 1.6 m wide, from 2 m to 220 m ahead.
    const half = 0.8;
    final left = <Offset>[], right = <Offset>[];
    final end = math.min(info.routeAlong.last, along + 220);
    for (var a = along + 2; a < end; a += 2) {
      final (x, y, hd) = _at(a);
      final nx = math.cos(hd), ny = -math.sin(hd); // to the right
      final l = project(x - nx * half, y - ny * half, 0);
      final rr = project(x + nx * half, y + ny * half, 0);
      if (l == null || rr == null) {
        if (left.isNotEmpty) break; // went behind the camera (U-turn)
        continue;
      }
      left.add(l);
      right.add(rr);
    }
    if (left.length < 2) return;
    final ribbon = Path()..moveTo(left.first.dx, left.first.dy);
    for (final p in left.skip(1)) {
      ribbon.lineTo(p.dx, p.dy);
    }
    for (final p in right.reversed) {
      ribbon.lineTo(p.dx, p.dy);
    }
    ribbon.close();
    const blue = Color(0xFF2F80ED);
    canvas.drawPath(
        ribbon,
        Paint()
          ..color = blue.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    canvas.drawPath(ribbon, Paint()..color = blue.withValues(alpha: 0.55));
    canvas.drawPath(
        ribbon,
        Paint()
          ..color = const Color(0xFF7FB6FF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);

    // White chevrons painted on the road every 8 m.
    final chev = Paint()..color = Colors.white.withValues(alpha: 0.9);
    final phase = along % 8;
    for (var a = along + 8 - phase; a < end - 2; a += 8) {
      final (x, y, hd) = _at(a);
      final fx = math.sin(hd), fy = math.cos(hd);
      final nx = math.cos(hd), ny = -math.sin(hd);
      final tip = project(x + fx * 1.0, y + fy * 1.0, 0.01);
      final l = project(x - nx * 0.6 - fx * 0.6, y - ny * 0.6 - fy * 0.6, 0.01);
      final m = project(x, y - 0, 0.01);
      final rr = project(x + nx * 0.6 - fx * 0.6, y + ny * 0.6 - fy * 0.6, 0.01);
      if (tip == null || l == null || m == null || rr == null) continue;
      canvas.drawPath(
          Path()
            ..moveTo(l.dx, l.dy)
            ..lineTo(tip.dx, tip.dy)
            ..lineTo(rr.dx, rr.dy)
            ..lineTo(m.dx, m.dy)
            ..close(),
          chev);
    }

    // Big turn sign floating above the real junction.
    final toTurn = info.maneuverAlong - along;
    if (toTurn > 3 && toTurn < 300 && info.type != null) {
      final (x, y, _) = _at(info.maneuverAlong);
      final p = project(x, y, 3.2);
      if (p != null && p.dx > -80 && p.dx < w + 80) {
        final dist = math.max(5.0, toTurn);
        final s = (1600 / dist).clamp(46.0, 130.0);
        canvas.drawCircle(p.translate(0, 3), s / 2,
            Paint()..color = const Color(0x66000000));
        canvas.drawCircle(p, s / 2, Paint()..color = blue);
        canvas.drawCircle(
            p,
            s / 2,
            Paint()
              ..color = Colors.white
              ..style = PaintingStyle.stroke
              ..strokeWidth = 4);
        final icon = maneuverIcon(info.type, info.modifier);
        final tp = TextPainter(
          text: TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: TextStyle(
                fontFamily: icon.fontFamily,
                package: icon.fontPackage,
                fontSize: s * 0.7,
                color: Colors.white),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
        // Pole down to the road.
        final base = project(x, y, 0);
        if (base != null) {
          canvas.drawLine(
              p.translate(0, s / 2),
              base,
              Paint()
                ..color = Colors.white70
                ..strokeWidth = 3);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_GeoArPainter old) => true;
}
