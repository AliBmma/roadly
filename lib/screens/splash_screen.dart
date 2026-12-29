import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../l10n.dart';
import 'intro_paths.dart';

/// Launch intro for ودّيني (Waddini): a road draws itself and curls into
/// the letter و (a car drives along it), then دّيني appears beside it to
/// complete the name, then "WADDINI" and the tagline. Tap to skip.
/// (و never joins the next letter, so the road-drawn و + دّيني reads right.)
class SplashScreen extends StatefulWidget {
  final Widget next;
  const SplashScreen({super.key, required this.next});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const _total = 3600; // ms
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: _total))
    ..forward();
  Timer? _timer;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: _total + 150), _go);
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

  /// 0..1 progress of a phase that runs from [startMs] for [lenMs].
  double _phase(double startMs, double lenMs, [Curve curve = Curves.easeOut]) {
    final t = ((_c.value * _total - startMs) / lenMs).clamp(0.0, 1.0);
    return curve.transform(t);
  }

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
            // Road: the head circle first, then stem + tail.
            final headP = _phase(200, 1000, const Cubic(.4, 0, .4, 1));
            final tailP = _phase(1200, 750, const Cubic(.4, 0, .2, 1));
            const hf = IntroPaths.headFraction;
            final road = hf * headP + (1 - hf) * tailP;
            // Camera: close and tilted over the road, then pulls back.
            final hold = _phase(0, 1130, Curves.linear);
            final pull = _phase(1130, 1570, const Cubic(.6, 0, .25, 1));
            final rot = (56 - 10 * hold) * (1 - pull);
            final zoom = 1 + ((3.3 - 0.6 * hold) - 1) * (1 - pull);
            final shift = (200 - IntroPaths.headCenter.dx) / 400 * (1 - pull);
            final rest = _phase(2200, 700);
            final latin = _phase(2700, 600);
            final tag = _phase(2900, 600);
            return Container(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, -0.3),
                  radius: 1.2,
                  colors: [Color(0xFF12305A), Color(0xFF0B1A33), Color(0xFF070E1D)],
                  stops: [0, .45, 1],
                ),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _IntroPainter(road: road, rest: rest, latin: latin, rot: rot, zoom: zoom, shift: shift),
                    ),
                  ),
                  Align(
                    alignment: const Alignment(0, 0.32),
                    child: Opacity(
                      opacity: tag,
                      child: Transform.translate(
                        offset: Offset(0, 6 * (1 - tag)),
                        child: Text(
                          tr('دليلك في شوارع بغداد', "Your guide to Baghdad's streets"),
                          style: const TextStyle(
                              color: Color(0xFFC9D4E8),
                              fontSize: 17,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 30,
                    child: SafeArea(
                      child: Opacity(
                        opacity: tag,
                        child: const Text('Ai Cell',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Color(0xFF7F8BA6),
                                fontSize: 12,
                                letterSpacing: 3,
                                fontWeight: FontWeight.w600)),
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

class _IntroPainter extends CustomPainter {
  final double road, rest, latin;
  final double rot, zoom, shift; // camera: tilt (deg), zoom, sideways (× width)
  _IntroPainter(
      {required this.road,
      required this.rest,
      required this.latin,
      this.rot = 0,
      this.zoom = 1,
      this.shift = 0});

  @override
  void paint(Canvas canvas, Size size) {
    // Fit the 400×300 design box like the website (86% width, max 460).
    final w = math.min(size.width * 0.86, 460.0);
    final s = w / 400;
    final ox = (size.width - w) / 2;
    final oy = size.height * 0.5 - 190 * s;
    canvas.save();
    // 3D camera around the head of و (like the website's CSS perspective).
    if (rot != 0 || zoom != 1 || shift != 0) {
      final hx = ox + IntroPaths.headCenter.dx * s,
          hy = oy + IntroPaths.headCenter.dy * s;
      final m = Matrix4.identity()
        ..translate(hx + shift * w, hy)
        ..setEntry(3, 2, 1 / 620)
        ..rotateX(rot * math.pi / 180)
        ..scale(zoom, zoom, 1)
        ..translate(-hx, -hy);
      canvas.transform(m.storage);
    }
    canvas.translate(ox, oy);
    canvas.scale(s);

    // ---- road (drawn up to [road] of its length)
    canvas.save();
    const rw = IntroPaths.roadWidth;
    final metric = IntroPaths.road().computeMetrics().first;
    final len = metric.length * road;
    if (len > 0) {
      final part = metric.extractPath(0, len);
      // 3D: shadow + side wall (thickness) under the road surface
      canvas.drawPath(
          part.shift(const Offset(0, 12)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = rw + 4
            ..color = Colors.black.withValues(alpha: .45)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
      for (final (dy, col) in [(8.0, const Color(0xFF1B2131)), (4.0, const Color(0xFF262E42))]) {
        canvas.drawPath(
            part.shift(Offset(0, dy)),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeWidth = rw + 4
              ..strokeJoin = StrokeJoin.round
              ..color = col);
      }
      canvas.drawPath(
          part,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = rw + 12
            ..color = const Color(0xFF2F80ED).withValues(alpha: .5)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
      canvas.drawPath(
          part,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = rw + 4
            ..strokeJoin = StrokeJoin.round
            ..color = const Color(0xFFE9EDF5));
      canvas.drawPath(
          part,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = rw
            ..strokeJoin = StrokeJoin.round
            ..shader = ui.Gradient.linear(const Offset(0, 300),
                const Offset(0, 100), [const Color(0xFF3A4358), const Color(0xFF5A6684)]));
      // yellow centre dashes
      final dash = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = rw * 0.12
        ..color = const Color(0xFFFFC72C);
      for (var d = 0.0; d < len; d += 11) {
        canvas.drawPath(metric.extractPath(d, math.min(d + 6, len)), dash);
      }
      // the car driving at the front of the road
      if (road < 0.98) {
        final tan = metric.getTangentForOffset(len);
        if (tan != null) {
          canvas.save();
          canvas.translate(tan.position.dx, tan.position.dy);
          canvas.rotate(-tan.angle + math.pi / 2);
          final car = Path()
            ..moveTo(0, -9)
            ..lineTo(7, 8)
            ..lineTo(0, 4)
            ..lineTo(-7, 8)
            ..close();
          canvas.drawPath(car, Paint()..color = Colors.white);
          canvas.drawPath(
              car,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2
                ..strokeJoin = StrokeJoin.round
                ..color = const Color(0xFF2F80ED));
          canvas.restore();
        }
      }
    }

    // ---- rest of the word: دّيني (same font's outlines, exact spacing)
    if (rest > 0) {
      canvas.save();
      canvas.translate(18 * (1 - rest), 0);
      canvas.drawPath(IntroPaths.rest(),
          Paint()..color = Colors.white.withValues(alpha: rest));
      canvas.restore();
    }
    canvas.restore();

    // ---- WADDINI
    if (latin > 0) {
      final tp = TextPainter(
        text: TextSpan(
          text: 'WADDINI',
          style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              letterSpacing: 9,
              color: const Color(0xFF8FB8FF).withValues(alpha: latin)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(200 - tp.width / 2 + 4.5, 278 + 6 * (1 - latin)));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IntroPainter old) =>
      old.road != road ||
      old.rest != rest ||
      old.latin != latin ||
      old.rot != rot ||
      old.zoom != zoom;
}
