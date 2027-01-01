import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n.dart';
import 'intro_paths.dart';

/// Launch intro for ودّيني (Waddini), a real 3D scene (same as the website):
/// a car drives as the road is built into the letter و (the real Noto Kufi
/// letter), with the camera low behind it; then the camera rises and pulls
/// back to a view from above and دّيني appears beside it. Tap to skip.
class SplashScreen extends StatefulWidget {
  final Widget next;
  const SplashScreen({super.key, required this.next});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const _end = 6.0; // seconds
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 6000))
    ..forward();
  Timer? _timer;
  bool _left = false;
  late final _Scene _scene = _Scene();

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 6600), _go);
  }

  void _go() {
    if (_left || !mounted) return;
    _left = true;
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 550),
      pageBuilder: (_, __, ___) => widget.next,
      transitionsBuilder: (_, a, __, child) =>
          FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  double _fade(double t, double start) =>
      Curves.easeOut.transform(((t - start) / 0.9).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF070E1D),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _go,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value * _end;
            final w = MediaQuery.sizeOf(context).width;
            final h = MediaQuery.sizeOf(context).height;
            final below = h * 0.44 + w * 0.19;
            return Container(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, -0.2),
                  radius: 1.2,
                  colors: [Color(0xFF12305A), Color(0xFF0B1A33), Color(0xFF070E1D)],
                  stops: [0, .45, 1],
                ),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(painter: _IntroPainter(_scene, t)),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: below + 34,
                    child: Opacity(
                      opacity: _fade(t, 4.8),
                      child: const Text('WADDINI',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: Color(0xFF8FB8FF),
                              fontSize: 17,
                              letterSpacing: 9,
                              fontWeight: FontWeight.w600)),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: below + 64,
                    child: Opacity(
                      opacity: _fade(t, 5.05),
                      child: Text(
                        tr('دليلك في شوارع بغداد', "Your guide to Baghdad's streets"),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Color(0xFFC9D4E8),
                            fontSize: 17,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 30,
                    child: SafeArea(
                      child: Opacity(
                        opacity: _fade(t, 5.05),
                        child: const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Ai Cell',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Color(0xFF7F8BA6),
                                    fontSize: 12,
                                    letterSpacing: 3,
                                    fontWeight: FontWeight.w600)),
                            SizedBox(height: 6),
                            Text('By Ali Basil',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Color(0xFF5F6B86),
                                    fontSize: 11,
                                    letterSpacing: 1,
                                    fontWeight: FontWeight.w500)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Road samples in world space: E = design x, N = −design y (on the ground).
class _Scene {
  static const n = 240;
  late final List<Offset> pts;
  late final double length;
  final Path rest = IntroPaths.rest();

  _Scene() {
    final m = IntroPaths.road().computeMetrics().first;
    length = m.length;
    pts = [
      for (var i = 0; i <= n; i++) _flip(m.getTangentForOffset(length * i / n)!.position),
    ];
  }

  static Offset _flip(Offset p) => Offset(p.dx, -p.dy);

  /// (x, y, heading) at distance s; straight extension before the start.
  (double, double, double) at(double s) {
    if (s <= 0) {
      final d = pts[1] - pts[0];
      final l = d.distance;
      return (pts[0].dx + d.dx / l * s, pts[0].dy + d.dy / l * s, math.atan2(d.dx, d.dy));
    }
    final f = math.min(n - 1e-6, s / length * n);
    final i = f.floor();
    final t = f - i;
    final a = pts[i], b = pts[math.min(n, i + 1)];
    return (a.dx + (b.dx - a.dx) * t, a.dy + (b.dy - a.dy) * t, math.atan2(b.dx - a.dx, b.dy - a.dy));
  }
}

class _V {
  final double x, y, z;
  const _V(this.x, this.y, this.z);
  _V operator -(_V o) => _V(x - o.x, y - o.y, z - o.z);
  double dot(_V o) => x * o.x + y * o.y + z * o.z;
  _V cross(_V o) => _V(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  _V norm() {
    final l = math.sqrt(x * x + y * y + z * z);
    return l == 0 ? this : _V(x / l, y / l, z / l);
  }

  static _V lerp(_V a, _V b, double t) =>
      _V(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t);
}

typedef _P = (double, double, double); // screen x, screen y, depth

class _IntroPainter extends CustomPainter {
  final _Scene sc;
  final double t;
  _IntroPainter(this.sc, this.t);

  static const headA = 0.5, headB = 3.2, tailB = 4.6, riseA = 2.2, riseB = 4.6;
  static const restA = 4.3;
  static const center = Offset(200, -178);
  static const finalH = 400.0;

  static double _clamp(double x) => x.clamp(0.0, 1.0).toDouble();
  static double _ease(double x) =>
      (x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2).toDouble();
  static double _easeOut(double x) => (1 - math.pow(1 - x, 3)).toDouble();

  double _built() {
    final l = sc.length;
    const hf = IntroPaths.headFraction;
    if (t < headB) return hf * l * _ease(_clamp((t - headA) / (headB - headA)));
    return l * (hf + (1 - hf) * _easeOut(_clamp((t - headB) / (tailB - headB))));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final s = _built();
    final k = _ease(_clamp((t - riseA) / (riseB - riseA)));
    // chase camera: follows the car's smoothed direction
    // smooth camera direction: weighted average of the road direction over
    // a long stretch behind the car, so the letter's corners don't jerk it
    final car = sc.at(s);
    var sx = 0.0, sy = 0.0;
    for (var d = -46.0; d <= 10; d += 4) {
      final q = sc.at(s + d);
      final wgt = 1 - (d + 18).abs() / 40;
      sx += math.sin(q.$3) * wgt;
      sy += math.cos(q.$3) * wgt;
    }
    final hd = math.atan2(sx, sy);
    final dx = math.sin(hd), dy = math.cos(hd);
    final chasePos = _V(car.$1 - dx * 46, car.$2 - dy * 46, 26);
    final chaseTgt = _V(car.$1 + dx * 34, car.$2 + dy * 34, 0);
    final finPos = _V(center.dx, center.dy, finalH);
    final finTgt = _V(center.dx, center.dy - 0.001, 0);
    final pos = _V.lerp(chasePos, finPos, k), tgt = _V.lerp(chaseTgt, finTgt, k);
    final up = _V.lerp(const _V(0, 0, 1), const _V(0, 1, 0), k).norm();
    final f = (tgt - pos).norm(), r = f.cross(up).norm(), u = r.cross(f);
    final fov = (64 - 4 * k) * math.pi / 180;
    final focal = w / 2 / math.tan(fov / 2);
    final cy = h * 0.44;
    _P? proj(double x, double y, double z) {
      final d = _V(x - pos.x, y - pos.y, z - pos.z);
      final zc = d.dot(f);
      if (zc < 0.8) return null;
      return (w / 2 + focal * d.dot(r) / zc, cy - focal * d.dot(u) / zc, zc);
    }

    Path polyline(Iterable<Offset> pts, double z) {
      final path = Path();
      var pen = false;
      for (final o in pts) {
        final p = proj(o.dx, o.dy, z);
        if (p == null) {
          pen = false;
          continue;
        }
        if (!pen) {
          path.moveTo(p.$1, p.$2);
          pen = true;
        } else {
          path.lineTo(p.$1, p.$2);
        }
      }
      return path;
    }

    // faint ground grid, fades while rising
    if (k < 0.99) {
      final grid = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF78A0FF).withValues(alpha: 0.16 * (1 - k));
      for (var g = -400.0; g <= 800; g += 40) {
        canvas.drawPath(
            polyline([for (var q = -400.0; q <= 600; q += 20) Offset(g, -q)], 0), grid);
        canvas.drawPath(
            polyline([for (var q = -400.0; q <= 600; q += 20) Offset(q, -g)], 0), grid);
      }
    }

    // road built so far: raised surface + side walls, far → near
    const top = 4.5, half = IntroPaths.roadWidth / 2;
    final count = math.max(2, (s / sc.length * _Scene.n).ceil());
    final cen = <Offset>[], lft = <Offset>[], rgt = <Offset>[];
    for (var i = 0; i <= count; i++) {
      final a = sc.at(math.min(s, sc.length * i / _Scene.n));
      final nx = math.cos(a.$3), ny = -math.sin(a.$3);
      cen.add(Offset(a.$1, a.$2));
      lft.add(Offset(a.$1 - nx * half, a.$2 - ny * half));
      rgt.add(Offset(a.$1 + nx * half, a.$2 + ny * half));
    }
    final quads = <(List<_P>, Color?, double, int)>[];
    for (var i = 0; i < cen.length - 1; i++) {
      List<_P?> q(Offset a, double za, Offset b, double zb, Offset c, double zc, Offset d, double zd) =>
          [proj(a.dx, a.dy, za), proj(b.dx, b.dy, zb), proj(c.dx, c.dy, zc), proj(d.dx, d.dy, zd)];
      final tl = q(lft[i], top, lft[i + 1], top, rgt[i + 1], top, rgt[i], top);
      final wl = q(lft[i], 0, lft[i + 1], 0, lft[i + 1], top, lft[i], top);
      final wr = q(rgt[i], 0, rgt[i + 1], 0, rgt[i + 1], top, rgt[i], top);
      for (final (qq, col) in [
        (wl, const Color(0xFF161C2B)),
        (wr, const Color(0xFF1E2537)),
        (tl, null),
      ]) {
        if (qq.any((p) => p == null)) continue;
        final v = qq.map((p) => p!).toList();
        final depth = (v[0].$3 + v[1].$3 + v[2].$3 + v[3].$3) / 4 + (col == null ? 0 : 0.01);
        quads.add((v, col, depth, i));
      }
    }
    quads.sort((a, b) => b.$3.compareTo(a.$3));
    // line widths scale smoothly from the car view to the top view
    final pc = proj(car.$1, car.$2, 0), pm = proj(center.dx, center.dy, 0);
    final scCar = pc == null ? 1.0 : focal / pc.$3, scTop = pm == null ? 1.0 : focal / pm.$3;
    final scale = math.min(2.2, scCar + (scTop - scCar) * k);
    // soft blue glow under the road
    if (s > 12) {
      canvas.drawPath(
          polyline(cen, 0),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = IntroPaths.roadWidth * 1.5 * scale
            ..color = const Color(0xFF2F80ED).withValues(alpha: 0.12 + 0.25 * k)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 12 * (0.4 + 0.6 * k)));
    }
    for (final (q, col, _, i) in quads) {
      final path = Path()..moveTo(q[0].$1, q[0].$2);
      for (var m = 1; m < 4; m++) {
        path.lineTo(q[m].$1, q[m].$2);
      }
      path.close();
      final c = col ?? (i.isOdd ? const Color(0xFF4B556F) : const Color(0xFF4D5772));
      canvas.drawPath(path, Paint()..color = c);
      if (col == null) {
        canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.8
              ..color = c);
      }
    }
    // white edges + yellow centre dashes
    final edgePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.2, 1.6 * scale)
      ..color = const Color(0xFFE9EDF5);
    canvas.drawPath(polyline(lft, top + 0.05), edgePaint);
    canvas.drawPath(polyline(rgt, top + 0.05), edgePaint);
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.0, 1.8 * scale)
      ..color = const Color(0xFFFFC72C);
    for (final m in polyline(cen, top + 0.05).computeMetrics()) {
      final on = 6 * scale, off = 5 * scale;
      for (var d = 0.0; d < m.length; d += on + off) {
        canvas.drawPath(m.extractPath(d, math.min(d + on, m.length)), dash);
      }
    }

    // the car at the front of the road
    if (s < sc.length - 0.5 || t < tailB + 0.15) {
      final hd2 = car.$3, fx = math.sin(hd2), fy = math.cos(hd2);
      final nx = math.cos(hd2), ny = -math.sin(hd2);
      const z = top + 0.3, sz = 5.5;
      final pts = [
        proj(car.$1 + fx * sz, car.$2 + fy * sz, z),
        proj(car.$1 - fx * sz * .8 + nx * sz * .75, car.$2 - fy * sz * .8 + ny * sz * .75, z),
        proj(car.$1 - fx * sz * .35, car.$2 - fy * sz * .35, z),
        proj(car.$1 - fx * sz * .8 - nx * sz * .75, car.$2 - fy * sz * .8 - ny * sz * .75, z),
      ];
      if (pts.every((p) => p != null)) {
        final path = Path()..moveTo(pts[0]!.$1, pts[0]!.$2);
        for (final p in pts.skip(1)) {
          path.lineTo(p!.$1, p.$2);
        }
        path.close();
        canvas.drawPath(
            path,
            Paint()
              ..color = const Color(0xFF2F80ED)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
        canvas.drawPath(path, Paint()..color = Colors.white);
        canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = const Color(0xFF2F80ED));
      }
    }

    // rest of the word on the ground once seen from above
    final a = _clamp((t - restA) / 1.0);
    if (a > 0) {
      final o = proj(0, 0, 0), ex = proj(1, 0, 0), ey = proj(0, -1, 0);
      if (o != null && ex != null && ey != null) {
        final m = Float64List.fromList([
          ex.$1 - o.$1, ex.$2 - o.$2, 0, 0, //
          ey.$1 - o.$1, ey.$2 - o.$2, 0, 0, //
          0, 0, 1, 0, //
          o.$1 + 14 * (1 - _easeOut(a)), o.$2, 0, 1,
        ]);
        canvas.save();
        canvas.transform(m);
        canvas.drawPath(
            sc.rest, Paint()..color = Colors.white.withValues(alpha: _easeOut(a)));
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_IntroPainter old) => old.t != t;
}
