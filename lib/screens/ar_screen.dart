import 'dart:math' as math;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n.dart';
import '../utils/format.dart';
import '../models/nav_route.dart';
import '../services/lane_detector.dart';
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

  /// Lane warning from the map (merge / lane ends), '' if none.
  final String laneAlert;
  final double laneAlertDistance;

  /// Lanes at the next junction (left → right), active = lanes to use.
  final List<LaneInfo> lanes;

  bool get hasGeo => routeAlong.length > 2 && fixTime != null;

  /// Point (east, north) and road heading (radians) at distance [a].
  (double, double, double) at(double a) {
    final al = routeAlong, e = routeE, n = routeN;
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

  /// Where the car is now: last fix + distance driven since (max 3 s).
  double alongNow() {
    final dt = (DateTime.now().difference(fixTime!).inMilliseconds / 1000.0)
        .clamp(0.0, 3.0);
    return alongAtFix + speedMs * dt;
  }

  const ArInfo({
    this.routeE = const [],
    this.routeN = const [],
    this.routeAlong = const [],
    this.alongAtFix = 0,
    this.maneuverAlong = 0,
    this.speedMs = 0,
    this.fixTime,
    this.laneAlert = '',
    this.lanes = const [],
    this.laneAlertDistance = 0,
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

/// Camera pose for one frame: where the phone is and where it looks.
class _Pose {
  final double cx, cy, height; // camera position (east, north, up) meters
  final double psi, elev, roll; // radians
  final double w, h, focal;
  late final List<double> f, r, u;
  late final double cr, sr;
  _Pose(this.cx, this.cy, this.height, this.psi, this.elev, this.roll, this.w,
      this.h, this.focal) {
    final sp = math.sin(psi), cp = math.cos(psi);
    final se = math.sin(elev), ce = math.cos(elev);
    f = [sp * ce, cp * ce, se];
    r = [cp, -sp, 0.0];
    u = [-sp * se, -cp * se, ce];
    cr = math.cos(roll);
    sr = math.sin(roll);
  }

  Offset? project(double ex, double ny, double up) {
    final dx = ex - cx, dy = ny - cy, dz = up - height;
    final zc = dx * f[0] + dy * f[1] + dz * f[2];
    if (zc < 1.2) return null;
    final xc = dx * r[0] + dy * r[1] + dz * r[2];
    final yc = dx * u[0] + dy * u[1] + dz * u[2];
    final px = focal * xc / zc, py = -focal * yc / zc;
    return Offset(w / 2 + px * cr - py * sr, h / 2 + px * sr + py * cr);
  }

  /// Screen point → camera-plane offsets with the roll removed.
  (double, double) unroll(Offset s) {
    final dx = s.dx - w / 2, dy = s.dy - h / 2;
    return (dx * cr + dy * sr, -dx * sr + dy * cr);
  }

  /// Sideways distance (m, + = right) of the road point seen at [s].
  /// Screen point → road point (sideways, forward) in meters from the camera.
  (double, double)? groundPoint(Offset s) {
    final (px, py) = unroll(s);
    final xc = px / focal, yc = -py / focal;
    final dirZ = yc * u[2] + f[2];
    if (dirZ > -0.01) return null;
    final t = height / -dirZ;
    final ce = math.cos(elev), se = math.sin(elev);
    return (t * xc, t * (ce - yc * se));
  }

  double? groundLateral(Offset s) {
    final (px, py) = unroll(s);
    final xc = px / focal, yc = -py / focal;
    final dirZ = yc * u[2] + f[2];
    if (dirZ > -0.01) return null;
    return (height / -dirZ) * xc;
  }
}

/// Live camera with the route, turn sign and lanes drawn on the real street.
/// Put the phone in its stand facing the road.
class ArScreen extends StatefulWidget {
  final ValueNotifier<ArInfo> info;
  final void Function(String)? onSpeak;
  const ArScreen({super.key, required this.info, this.onSpeak});

  @override
  State<ArScreen> createState() => _ArScreenState();
}

class _ArScreenState extends State<ArScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  CameraController? _cam;
  String? _error;

  // Phone orientation: "up" in phone axes, fused from gyroscope (fast,
  // smooth) and accelerometer (slow, no drift). Heading: road direction
  // with the gyroscope's turn rate filling in between GPS fixes.
  double _gx = 0, _gy = 1, _gz = 0; // unit "up" vector in device axes
  StreamSubscription<AccelerometerEvent>? _acc;
  StreamSubscription<GyroscopeEvent>? _gyro;
  StreamSubscription<MagnetometerEvent>? _mag;
  double _mx = 0, _my = 0, _mz = 0;
  bool _magOk = false;
  static const _declination = 5.0; // magnetic → true north in Baghdad (°)
  DateTime _roadSeenAt = DateTime(2000);
  bool _gyroOk = false;
  DateTime? _gyroLast;
  double? _psiEst; // fused heading (radians)
  late final Ticker _ticker;

  // Calibration (saved).
  // Lens angle along the picture's LONG side (most phone main cameras ≈ 66°).
  double _fov = 66, _yaw = 0, _height = 1.3;
  // The road nearest the car is hidden by the dashboard: start the path here.
  double _startDist = 9;
  // The car drives right of the street's centre line: + = right (m).
  double _side = 1;

  // Corrections learned from the lane lines the camera sees.
  final _detector = LaneDetector();
  LaneResult? _lanes;
  bool _busy = false;
  DateTime _lastFrame = DateTime(2000);
  double _yawAuto = 0, _pitchAuto = 0, _lateral = 0; // deg, deg, m
  DateTime _laneSeen = DateTime(2000);
  _Pose? _pose;

  // Which lane I'm in (0 = leftmost), from all the lane lines in view.
  final List<int> _laneHist = [];
  int? _myLane;
  int _laneTotal = 0;
  double _laneW = 3.5;
  DateTime _multiSeen = DateTime(2000);
  String _spokenKey = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
    _acc = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval)
        .listen((e) {
      final n = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
      if (n < 1) return;
      // With the gyroscope the accelerometer only slowly removes drift;
      // without it, it is the only (smoothed) source.
      final k = _gyroOk ? 0.02 : 0.06;
      _gx += (e.x / n - _gx) * k;
      _gy += (e.y / n - _gy) * k;
      _gz += (e.z / n - _gz) * k;
      _normUp();
    });
    _mag = magnetometerEventStream(samplingPeriod: SensorInterval.gameInterval)
        .listen((e) {
      const k = 0.1;
      _mx += (e.x - _mx) * k;
      _my += (e.y - _my) * k;
      _mz += (e.z - _mz) * k;
      final f = math.sqrt(_mx * _mx + _my * _my + _mz * _mz);
      _magOk = f > 15 && f < 90; // µT; outside this the field is disturbed
    }, onError: (_) => _magOk = false, cancelOnError: true);
    _gyro = gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval)
        .listen((e) {
      final now = DateTime.now();
      final last = _gyroLast;
      _gyroLast = now;
      if (last == null) return;
      final dt = (now.difference(last).inMicroseconds / 1e6).clamp(0.0, 0.05);
      _gyroOk = true;
      // Up vector in phone axes turns opposite to the phone: du = -(w × u) dt
      final cx = e.y * _gz - e.z * _gy;
      final cy = e.z * _gx - e.x * _gz;
      final cz = e.x * _gy - e.y * _gx;
      _gx -= cx * dt;
      _gy -= cy * dt;
      _gz -= cz * dt;
      _normUp();
      // Turn rate around the world vertical → heading change (clockwise +).
      final wUp = e.x * _gx + e.y * _gy + e.z * _gz;
      final p = _psiEst;
      if (p != null) _psiEst = p - wUp * dt;
    }, onError: (_) => _gyroOk = false, cancelOnError: true);
    _ticker = createTicker((_) {
      if (mounted) setState(() {});
    })..start();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        _fov = p.getDouble('ar.lens') ?? 66;
        _yaw = p.getDouble('ar.yaw') ?? 0;
        _height = p.getDouble('ar.height') ?? 1.3;
        _startDist = p.getDouble('ar.start') ?? 9;
        _side = p.getDouble('ar.side') ?? 1;
        _lateral = _side;
      });
    });
  }

  void _normUp() {
    final n = math.sqrt(_gx * _gx + _gy * _gy + _gz * _gz);
    if (n < 1e-6) return;
    _gx /= n;
    _gy /= n;
    _gz /= n;
  }

  /// Heading (radians, clockwise from true north) the back camera points,
  /// tilt-compensated from gravity + magnetic field. Null if unusable.
  // ignore: unused_element
  double? _compassHeading() {
    if (!_magOk) return null;
    // East = M × Up, North = Up × East (phone axes).
    final ux = _gx, uy = _gy, uz = _gz;
    var ex = _my * uz - _mz * uy, ey = _mz * ux - _mx * uz, ez = _mx * uy - _my * ux;
    final en = math.sqrt(ex * ex + ey * ey + ez * ez);
    if (en < 1e-3) return null;
    ex /= en;
    ey /= en;
    ez /= en;
    final nz = ux * ey - uy * ex;
    // Camera looks along -z.
    final east = -ez, north = -nz;
    if (east * east + north * north < 1e-4) return null; // pointing straight down/up
    return math.atan2(east, north) + _declination * math.pi / 180;
  }

  static double _wrap(double a) {
    while (a > math.pi) {
      a -= 2 * math.pi;
    }
    while (a < -math.pi) {
      a += 2 * math.pi;
    }
    return a;
  }

  Future<void> _start() async {
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
          orElse: () => cams.first);
      final c = CameraController(back, ResolutionPreset.high,
          enableAudio: false,
          imageFormatGroup: Platform.isIOS
              ? ImageFormatGroup.bgra8888
              : ImageFormatGroup.yuv420);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _cam = c);
      await c.startImageStream(_onFrame);
    } catch (e) {
      if (mounted) {
        setState(() => _error = tr(
            'تعذّر فتح الكاميرا. اسمح للتطبيق باستخدام الكاميرا من إعدادات الهاتف.',
            'Could not open the camera. Allow camera access in phone settings.'));
      }
    }
  }

  // ---- Lane vision -----------------------------------------------------------

  /// Processing image (portrait) → screen, matching the cover-fit preview.
  Offset _toScreen(LaneResult l, double x, double y) {
    final cam = _cam!;
    final pose = _pose!;
    final pw = cam.value.previewSize?.height ?? 720;
    final ph = cam.value.previewSize?.width ?? 1280;
    final c = math.max(pose.w / pw, pose.h / ph);
    final ox = (pose.w - pw * c) / 2, oy = (pose.h - ph * c) / 2;
    return Offset(ox + x * pw / l.width * c, oy + y * ph / l.height * c);
  }

  double _fromScreenY(double sy) {
    final cam = _cam, pose = _pose;
    if (cam == null || pose == null) return 0.5;
    final ph = cam.value.previewSize?.width ?? 1280;
    final pw = cam.value.previewSize?.height ?? 720;
    final c = math.max(pose.w / pw, pose.h / ph);
    final oy = (pose.h - ph * c) / 2;
    return ((sy - oy) / c) / ph;
  }

  void _onFrame(CameraImage img) {
    final now = DateTime.now();
    if (_busy || now.difference(_lastFrame).inMilliseconds < 110) return;
    final pose = _pose, cam = _cam;
    if (pose == null || cam == null) return;
    _busy = true;
    _lastFrame = now;
    try {
      // Horizon row from the current pose (keeps the search on the road).
      final hz = pose.h / 2 - pose.focal * math.tan(-pose.elev);
      final res = _detector.process(
          img, cam.description.sensorOrientation, _fromScreenY(hz));
      if (res == null) return;
      _lanes = res;
      _learn(res, pose);
      _estimateLane(res, pose);
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  void _learn(LaneResult res, _Pose pose) {
    final info = widget.info.value;
    // Kerbs / road edges: keep the path on the road side of the nearest one
    // (one lane in from it), even at night and without lane markings.
    final yr0 = res.height * 0.88;
    if (res.edges.isNotEmpty) {
      _roadSeenAt = DateTime.now();
      // Road edges on each side of the car: kerb/median on the left (road on
      // its right) and on the right (road on its left). Keep the path between
      // them, at least half a lane in from each.
      double? leftEdge, rightEdge;
      for (final e in res.edges) {
        final x = pose.groundLateral(_toScreen(res, e.line.xAt(yr0), yr0));
        if (x == null || x.abs() > 25) continue;
        if (!e.roadOnLeft && x < 0.5) {
          if (leftEdge == null || x > leftEdge) leftEdge = x;
        } else if (e.roadOnLeft && x > -0.5) {
          if (rightEdge == null || x < rightEdge) rightEdge = x;
        }
      }
      var target = _lateral;
      if (leftEdge != null && target < leftEdge + 1.75) target = leftEdge + 1.75;
      if (rightEdge != null && target > rightEdge - 1.75) target = rightEdge - 1.75;
      if (leftEdge != null && rightEdge != null && rightEdge - leftEdge < 4.5) {
        target = (leftEdge + rightEdge) / 2; // narrow street: the middle
      }
      _lateral += (target - _lateral) * 0.3;
      // The strongest edge runs along the road: its direction fixes the
      // compass (camera really points at road heading − edge angle).
      if (info.hasGeo) {
        final main = res.edges.first.line;
        final farY = res.roiTop + (res.height * 0.96 - res.roiTop) * 0.35;
        final ga = pose.groundPoint(_toScreen(res, main.xAt(yr0), yr0));
        final gb = pose.groundPoint(_toScreen(res, main.xAt(farY), farY));
        if (ga != null && gb != null && gb.$2 - ga.$2 > 3) {
          final ang = math.atan2(gb.$1 - ga.$1, gb.$2 - ga.$2);
          final (_, _, hRoad) = info.at(info.alongNow() + 10);
          final yawTarget =
              _wrap(hRoad - ang - (_psiEst ?? hRoad)) * 180 / math.pi - _yaw;
          if (yawTarget.abs() < 15) {
            _yawAuto += (yawTarget.clamp(-12.0, 12.0) - _yawAuto) * 0.05;
          }
        }
      }
    }
    final l = res.left, r = res.right;
    if (l == null && r == null) {
      if (DateTime.now().difference(_laneSeen).inMilliseconds > 1500) {
        _lateral += (_side - _lateral) * 0.1; // back to the usual lane
      }
      return;
    }
    _laneSeen = DateTime.now();
    // Lane centre near the car → shift the path into the real lane.
    final yr = res.height * 0.88;
    double? x;
    if (l != null && r != null && !res.converging) {
      final xl = pose.groundLateral(_toScreen(res, l.xAt(yr), yr));
      final xr = pose.groundLateral(_toScreen(res, r.xAt(yr), yr));
      if (xl != null && xr != null) {
        final width = xr - xl;
        if (width > 2.2 && width < 5.5) x = (xl + xr) / 2;
      }
    } else if (l != null) {
      final xl = pose.groundLateral(_toScreen(res, l.xAt(yr), yr));
      if (xl != null && xl < -0.5 && xl > -3.5) x = xl + 1.75;
    } else if (r != null) {
      final xr = pose.groundLateral(_toScreen(res, r.xAt(yr), yr));
      if (xr != null && xr > 0.5 && xr < 3.5) x = xr - 1.75;
    }
    if (x != null) _lateral += (x - _lateral) * 0.2;

    // Vanishing point → fix heading and tilt (only on straight road, moving).
    if (l == null || r == null || res.converging || !info.hasGeo) return;
    if (info.speedMs < 4) return;
    final a = info.alongNow();
    final (_, _, h1) = info.at(a + 10);
    final (_, _, h2) = info.at(a + 120);
    var turn = (h2 - h1).abs();
    if (turn > math.pi) turn = 2 * math.pi - turn;
    if (turn > 4 * math.pi / 180) return;
    final yv = (r.b - l.b) / (l.a - r.a);
    final vp = _toScreen(res, l.xAt(yv), yv);
    final (px, py) = pose.unroll(vp);
    // The road we see is at angle δ from the camera axis, so the camera
    // really points at (road − δ). Correct the compass/gyro bias toward it.
    final trueCam = h1 - math.atan(px / pose.focal);
    final yawTarget =
        _wrap(trueCam - (_psiEst ?? trueCam)) * 180 / math.pi - _yaw;
    final eTrue = math.atan(py / pose.focal);
    final eGrav = pose.elev - _pitchAuto * math.pi / 180;
    final pitchTarget = (eTrue - eGrav) * 180 / math.pi;
    _yawAuto += ((yawTarget.clamp(-12.0, 12.0)) - _yawAuto) * 0.08;
    _pitchAuto += ((pitchTarget.clamp(-12.0, 12.0)) - _pitchAuto) * 0.08;
  }

  // ---- Lane advice -----------------------------------------------------------

  void _estimateLane(LaneResult res, _Pose pose) {
    if (res.all.length < 2) return;
    final yr = res.height * 0.85;
    final lat = <double>[];
    for (final ln in res.all) {
      final x = pose.groundLateral(_toScreen(res, ln.xAt(yr), yr));
      if (x != null && x.abs() < 16) lat.add(x);
    }
    lat.sort();
    final lefts = lat.where((x) => x < 0).toList();
    final rights = lat.where((x) => x > 0).toList();
    if (lefts.isEmpty || rights.isEmpty) return;
    final w = rights.first - lefts.last;
    if (w < 2.4 || w > 5.0) return;
    _laneW += (w - _laneW) * 0.2;
    // Count lines spaced like lanes, going outwards from my lane.
    int chain(Iterable<double> xs) {
      var n = 0;
      double? prev;
      for (final x in xs) {
        if (prev == null) {
          n = 1;
          prev = x;
          continue;
        }
        final gap = (x - prev).abs();
        if (gap < _laneW * 0.6) continue; // double line / noise
        if (gap > _laneW * 1.5) break; // gap: unsure beyond this
        n++;
        prev = x;
      }
      return n;
    }

    final lanesLeft = chain(lefts.reversed) - 1;
    final lanesRight = chain(rights) - 1;
    final visible = lanesLeft + lanesRight + 1;
    final info = widget.info.value;
    final n = info.lanes.length > 1 ? info.lanes.length : visible;
    if (n < 2) return;
    var idx = lanesLeft;
    if (visible < n && lanesRight < lanesLeft) idx = n - 1 - lanesRight;
    idx = idx.clamp(0, n - 1).toInt();
    _laneHist.add(idx);
    if (_laneHist.length > 9) _laneHist.removeAt(0);
    final counts = <int, int>{};
    for (final i in _laneHist) {
      counts[i] = (counts[i] ?? 0) + 1;
    }
    _myLane = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    _laneTotal = n;
    _multiSeen = DateTime.now();
  }

  /// Lanes that lead to the destination at the next junction.
  Set<int> _targets(ArInfo info, int n) {
    if (n < 2) return const {};
    if (info.lanes.length == n && info.lanes.any((l) => l.active)) {
      return {
        for (var i = 0; i < n; i++)
          if (info.lanes[i].active) i
      };
    }
    if (info.distanceToManeuver > 800) return const {};
    final mod = info.modifier ?? '';
    final type = info.type ?? '';
    if (type == 'arrive') return const {};
    if (mod == 'uturn' || mod.contains('left')) return {0};
    if (mod.contains('right')) return {n - 1};
    return const {};
  }

  String _lanes1(int k, bool right) {
    final side = right ? tr('اليمين', 'the right') : tr('اليسار', 'the left');
    if (!L10n.ar) {
      return 'Move $k lane${k > 1 ? 's' : ''} to $side';
    }
    if (k == 1) return 'انتقل مساراً واحداً إلى $side';
    if (k == 2) return 'انتقل مسارين إلى $side';
    return 'انتقل $k مسارات إلى $side';
  }

  /// (advice text, lanes to move (+ right), lanes total, my lane, targets)
  (String, int, int, int?, Set<int>) _advice(ArInfo info) {
    final fresh = DateTime.now().difference(_multiSeen).inMilliseconds < 1500;
    final n = info.lanes.length > 1
        ? info.lanes.length
        : (fresh ? _laneTotal : 0);
    final targets = _targets(info, n);
    if (targets.isEmpty) return ('', 0, n, fresh ? _myLane : null, targets);
    final my = fresh ? _myLane : null;
    if (my == null) {
      final allRight = targets.every((t) => t >= n / 2);
      final allLeft = targets.every((t) => t < n / 2);
      final txt = allRight
          ? tr('الزم المسار الأيمن', 'Keep to the right lane')
          : allLeft
              ? tr('الزم المسار الأيسر', 'Keep to the left lane')
              : '';
      return (txt, 0, n, null, targets);
    }
    if (targets.contains(my)) {
      return (tr('أنت في المسار الصحيح', 'You are in the right lane'), 0, n,
          my, targets);
    }
    var best = targets.first;
    for (final t in targets) {
      if ((t - my).abs() < (best - my).abs()) best = t;
    }
    final k = best - my;
    return (_lanes1(k.abs(), k > 0), k, n, my, targets);
  }

  // ---- Calibration -----------------------------------------------------------

  Future<void> _saveCalib() async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble('ar.lens', _fov);
    await p.setDouble('ar.yaw', _yaw);
    await p.setDouble('ar.height', _height);
    await p.setDouble('ar.start', _startDist);
    await p.setDouble('ar.side', _side);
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
                      child: Text(
                          '${v.toStringAsFixed(unit == 'm' ? 1 : 0)}$unit',
                          style: const TextStyle(color: Colors.white70))),
                ]),
              );
          return SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                    tr('اضبط حتى يقع الخط الأزرق على الشارع. يتحسّن الضبط تلقائياً عندما ترى الكاميرا خطوط المسارات.',
                        'Adjust until the blue line sits on the street. It also self-corrects when the camera sees lane lines.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15)),
              ),
              slider(tr('اتجاه يمين/يسار', 'Left / right'), _yaw, -20, 20, '°',
                  (x) => _yaw = x),
              slider(tr('زاوية العدسة', 'Lens angle'), _fov, 50, 90, '°',
                  (x) => _fov = x),
              slider(tr('بداية الخط', 'Path starts'), _startDist, 3, 20, 'm',
                  (x) => _startDist = x),
              slider(tr('ارتفاع الهاتف', 'Phone height'), _height, 0.8, 2.0,
                  'm', (x) => _height = x),
              slider(tr('مكان المسار يمين/يسار', 'Path right / left'), _side, -4, 4,
                  'm', (x) {
                _lateral += x - _side;
                _side = x;
              }),
              TextButton(
                onPressed: () {
                  set(() {
                    _yawAuto = 0;
                    _pitchAuto = 0;
                    _lateral = _side;
                  });
                },
                child: Text(tr('إعادة الضبط التلقائي', 'Reset auto-correction')),
              ),
              const SizedBox(height: 6),
            ]),
          );
        },
      ),
    );
  }

  // ---- Lifecycle -------------------------------------------------------------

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
    _gyro?.cancel();
    _mag?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    final c = _cam;
    _cam = null;
    if (c != null) {
      (c.value.isStreamingImages ? c.stopImageStream() : Future.value())
          .whenComplete(c.dispose);
    }
    super.dispose();
  }

  _Pose? _makePose(ArInfo info, Size size) {
    if (!info.hasGeo) return null;
    final g = math.sqrt(_gx * _gx + _gy * _gy + _gz * _gz);
    if (g < 0.5) return null;
    final along = info.alongNow();
    final (cx, cy, _) = info.at(along);
    final (ax, ay, _) = info.at(along + 12);
    final road = math.atan2(ax - cx, ay - cy);
    // Where the camera really points. The phone sits in a holder facing the
    // road, so the direction of the road under the car is the reference;
    // the gyroscope follows quick changes (turning, bumps) in between.
    // The compass is NOT trusted while driving: the car's metal bends it by
    // 20° or more, differently for every direction (seen in a test trip).
    final (hx, hy, _) = info.at(along + 4);
    final under = math.atan2(hx - cx, hy - cy);
    final (tx, ty, _) = info.at(along + 30);
    final ahead = math.atan2(tx - cx, ty - cy);
    final turning = _wrap(ahead - under).abs() > 8 * math.pi / 180;
    final moving = info.speedMs > 1.5;
    final ref = moving ? under : (_psiEst ?? road);
    // Learn fast on straight road, slowly in turns (the car lags the route there).
    final k = !moving ? 0.0 : (turning ? 0.004 : (_gyroOk ? 0.025 : 0.12));
    final p = _psiEst ?? ref;
    _psiEst = _wrap(p + _wrap(ref - p) * (_psiEst == null ? 1.0 : k));
    final heading = _psiEst!;
    final psi = heading + (_yaw + _yawAuto) * math.pi / 180;
    final elev = math.asin((-_gz / g).clamp(-1.0, 1.0)) +
        _pitchAuto * math.pi / 180;
    final roll = math.atan2(_gx, _gy);
    // The camera picture is zoomed to fill the tall screen (cover), so the
    // screen shows much less width than the lens sees. Work out the focal
    // length from the picture's long side as actually shown on screen
    // (before: 52° across the screen width, ~1.7× too wide → the path was
    // drawn small and "floating" near the horizon instead of on the road).
    final cam = _cam;
    final ph = (cam?.value.previewSize?.width ?? 1920).toDouble();
    final pw = (cam?.value.previewSize?.height ?? 1080).toDouble();
    final scale = math.max(size.width / pw, size.height / ph);
    final focal = (ph * scale / 2) / math.tan(_fov * math.pi / 360);
    return _Pose(cx, cy, _height, psi, elev, roll, size.width, size.height, focal);
  }

  @override
  Widget build(BuildContext context) {
    final cam = _cam;
    final size = MediaQuery.sizeOf(context);
    final info = widget.info.value;
    final pose = _makePose(info, size);
    _pose = pose;

    // Lane lines the camera found, in screen coordinates.
    final seen = <(Offset, Offset)>[];
    final lanes = _lanes;
    final fresh = DateTime.now().difference(_laneSeen).inMilliseconds < 900 ||
        DateTime.now().difference(_roadSeenAt).inMilliseconds < 900;
    if (lanes != null && cam != null && pose != null && fresh) {
      final roadFresh =
          DateTime.now().difference(_roadSeenAt).inMilliseconds < 900;
      for (final ln in [lanes.left, lanes.right,
          if (roadFresh && lanes.left == null) lanes.roadLeft,
          if (roadFresh && lanes.right == null) lanes.roadRight]) {
        if (ln == null) continue;
        final yTop = lanes.roiTop + (lanes.height - lanes.roiTop) * 0.25;
        final yBot = lanes.height * 0.97;
        seen.add((
          _toScreen(lanes, ln.xAt(yBot), yBot),
          _toScreen(lanes, ln.xAt(yTop), yTop)
        ));
      }
    }
    final merging = fresh && (lanes?.converging ?? false);
    final (advice, move, nLanes, myLane, targets) = _advice(info);
    if (move != 0 && info.distanceToManeuver < 900) {
      final key = '${info.maneuverAlong.round()}:$move';
      if (key != _spokenKey) {
        _spokenKey = key;
        widget.onSpeak?.call(advice);
      }
    }
    final alert = info.laneAlert.isNotEmpty
        ? '${info.laneAlert} · ${formatDistance(info.laneAlertDistance)}'
        : merging
            ? tr('المسارات تندمج أمامك', 'Lanes merging ahead')
            : '';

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
          if (pose != null)
            Positioned.fill(
              child: CustomPaint(
                painter: _GeoArPainter(
                  info: info,
                  pose: pose,
                  lateral: _lateral,
                  startDist: _startDist,
                  laneChange: move * _laneW,
                  seenLanes: seen,
                  merging: merging,
                ),
              ),
            ),
          _Hud(info: info, drawGuide: pose == null, alert: alert),
          if (advice.isNotEmpty)
            SafeArea(
              child: Padding(
                padding: EdgeInsets.only(top: alert.isEmpty ? 150 : 205),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: _LaneAdvice(
                    text: advice,
                    move: move,
                    total: nLanes,
                    mine: myLane,
                    targets: targets,
                  ),
                ),
              ),
            ),
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: NavSquareButton(
                  icon: Icons.view_in_ar,
                  label: '3D',
                  active: true,
                  tooltip: tr('رجوع لعرض 3D', 'Back to 3D view'),
                  onTap: () => Navigator.of(context).pop(true),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.bottomEnd,
              child: Padding(
                padding:
                    const EdgeInsets.only(bottom: 140, right: 14, left: 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (fresh && seen.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                            color: kNavPanel,
                            borderRadius: BorderRadius.circular(12)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.remove_red_eye,
                              color: Color(0xFF2ECC71), size: 16),
                          const SizedBox(width: 6),
                          Text(tr('يرى الشارع', 'Street seen'),
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 13)),
                        ]),
                      ),
                    Material(
                      color: kNavPanel,
                      shape: const CircleBorder(),
                      child: IconButton(
                        color: Colors.white,
                        tooltip: tr('ضبط الواقع المعزز', 'Calibrate AR'),
                        icon: const Icon(Icons.tune),
                        onPressed: _calibrate,
                      ),
                    ),
                  ],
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
  final String alert;
  const _Hud({required this.info, this.drawGuide = true, this.alert = ''});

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
        if (alert.isNotEmpty)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(top: 150),
              child: Align(
                alignment: Alignment.topCenter,
                child: LaneAlertChip(text: alert, distance: -1),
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


/// Draws the real route ahead on the camera image: the blue path lies on the
/// street (shifted into the lane the camera sees), bends where the real
/// junction is, and a turn sign floats above it.
class _GeoArPainter extends CustomPainter {
  final ArInfo info;
  final _Pose pose;
  final double lateral; // m, + = right
  final double laneChange; // m to the recommended lane, + = right
  final double startDist; // path starts this far ahead (dashboard hides the rest)
  final List<(Offset, Offset)> seenLanes;
  final bool merging;
  _GeoArPainter({
    required this.info,
    required this.pose,
    required this.lateral,
    this.laneChange = 0,
    this.startDist = 9,
    required this.seenLanes,
    required this.merging,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final along = info.alongNow();

    // Lane lines the camera recognised.
    final laneColor = merging ? const Color(0xFFFF9800) : Colors.white;
    for (final (a, b) in seenLanes) {
      canvas.drawLine(
          a,
          b,
          Paint()
            ..color = laneColor.withValues(alpha: 0.35)
            ..strokeWidth = 16
            ..strokeCap = StrokeCap.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      canvas.drawLine(
          a,
          b,
          Paint()
            ..color = laneColor
            ..strokeWidth = 5
            ..strokeCap = StrokeCap.round);
    }

    // Path into the seen lane near the car, back to the route by the turn.
    double shift(double a) {
      final d = a - along;
      // Smooth lane change into the recommended lane (12 m → 45 m ahead).
      final t = ((d - 12) / 33).clamp(0.0, 1.0);
      final s = lateral + laneChange * t * t * (3 - 2 * t);
      if (d < 80) return s;
      return s * math.max(0, 1 - (d - 80) / 70);
    }

    const half = 0.8;
    final left = <Offset>[], right = <Offset>[];
    final end = math.min(info.routeAlong.last, along + 220);
    for (var a = along + startDist; a < end; a += 2) {
      final (x, y, hd) = info.at(a);
      final nx = math.cos(hd), ny = -math.sin(hd); // to the right
      final s = shift(a);
      final l = pose.project(x + nx * (s - half), y + ny * (s - half), 0);
      final rr = pose.project(x + nx * (s + half), y + ny * (s + half), 0);
      if (l == null || rr == null) {
        if (left.isNotEmpty) break;
        continue;
      }
      left.add(l);
      right.add(rr);
    }
    const blue = Color(0xFF2F80ED);
    if (left.length >= 2) {
      final ribbon = Path()..moveTo(left.first.dx, left.first.dy);
      for (final p in left.skip(1)) {
        ribbon.lineTo(p.dx, p.dy);
      }
      for (final p in right.reversed) {
        ribbon.lineTo(p.dx, p.dy);
      }
      ribbon.close();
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
      for (var a = along + startDist + 4 - (along + startDist + 4) % 8; a < end - 2; a += 8) {
        final (x0, y0, hd) = info.at(a);
        final fx = math.sin(hd), fy = math.cos(hd);
        final nx = math.cos(hd), ny = -math.sin(hd);
        final s = shift(a);
        final x = x0 + nx * s, y = y0 + ny * s;
        final tip = pose.project(x + fx * 1.0, y + fy * 1.0, 0.01);
        final l = pose.project(
            x - nx * 0.6 - fx * 0.6, y - ny * 0.6 - fy * 0.6, 0.01);
        final m = pose.project(x, y, 0.01);
        final rr = pose.project(
            x + nx * 0.6 - fx * 0.6, y + ny * 0.6 - fy * 0.6, 0.01);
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
    }

    // Big turn sign floating above the real junction.
    final toTurn = info.maneuverAlong - along;
    if (toTurn > 3 && toTurn < 300 && info.type != null) {
      final (x, y, _) = info.at(info.maneuverAlong);
      final p = pose.project(x, y, 3.2);
      if (p != null && p.dx > -80 && p.dx < w + 80) {
        final dist = math.max(5.0, toTurn);
        final s = (1600 / dist).clamp(46.0, 130.0);
        final base = pose.project(x, y, 0);
        if (base != null) {
          canvas.drawLine(
              p.translate(0, s / 2),
              base,
              Paint()
                ..color = Colors.white70
                ..strokeWidth = 3);
        }
        canvas.drawCircle(
            p.translate(0, 3), s / 2, Paint()..color = const Color(0x66000000));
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
      }
    }
  }

  @override
  bool shouldRepaint(_GeoArPainter old) => true;
}


/// Lane picture: one box per lane, the car in my lane, green = lanes to use.
class _LaneAdvice extends StatelessWidget {
  final String text;
  final int move, total;
  final int? mine;
  final Set<int> targets;
  const _LaneAdvice(
      {required this.text,
      required this.move,
      required this.total,
      required this.mine,
      required this.targets});

  @override
  Widget build(BuildContext context) {
    final ok = move == 0 && mine != null;
    final color = ok ? const Color(0xFF19B36B) : const Color(0xFF2F80ED);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: kNavPanel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color, width: 2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(
                ok
                    ? Icons.check_circle
                    : move > 0
                        ? Icons.arrow_forward
                        : move < 0
                            ? Icons.arrow_back
                            : Icons.add_road,
                color: color,
                size: 26),
            const SizedBox(width: 8),
            Flexible(
              child: Text(text,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800)),
            ),
          ]),
          if (total >= 2 && total <= 8)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              // Lanes are always drawn left → right.
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < total; i++)
                      Container(
                        width: 38,
                        height: 34,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: targets.contains(i)
                              ? const Color(0xFF19B36B)
                              : const Color(0x33FFFFFF),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: i == mine
                            ? const Icon(Icons.directions_car,
                                color: Colors.white, size: 22)
                            : null,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
