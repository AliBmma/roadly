import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../l10n.dart';
import '../widgets/nav_widgets.dart' show kBrand;

/// Launch screen: animated "طيز" logo while the intro sound plays,
/// then fades into the map. Tap anywhere to skip.
class SplashScreen extends StatefulWidget {
  final Widget next;
  const SplashScreen({super.key, required this.next});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  static const _length = Duration(milliseconds: 3600);

  final _player = AudioPlayer();
  late final AnimationController _intro =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))
        ..forward();
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))
        ..repeat();
  Timer? _timer;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _player
        .play(AssetSource('sounds/intro.m4a'))
        .catchError((Object e) => debugPrint('intro sound: $e'));
    _timer = Timer(_length, _go);
  }

  void _go() {
    if (_left || !mounted) return;
    _left = true;
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 600),
      pageBuilder: (_, __, ___) => widget.next,
      transitionsBuilder: (_, a, __, child) =>
          FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _intro.dispose();
    _pulse.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logo = CurvedAnimation(parent: _intro, curve: const Interval(0, 0.6, curve: Curves.elasticOut));
    final text = CurvedAnimation(parent: _intro, curve: const Interval(0.35, 0.85, curve: Curves.easeOutCubic));
    final tag = CurvedAnimation(parent: _intro, curve: const Interval(0.6, 1, curve: Curves.easeOut));

    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _go,
        child: Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0B1630), Color(0xFF1F2A44), Color(0xFF0E3B5C)],
            ),
          ),
          child: Stack(
            children: [
              // Faint road lines in the background.
              Positioned.fill(child: CustomPaint(painter: _RoadsPainter(_intro))),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Pin logo with sound-wave rings.
                    SizedBox(
                      width: 220,
                      height: 220,
                      child: AnimatedBuilder(
                        animation: _pulse,
                        builder: (_, __) => CustomPaint(
                          painter: _WavesPainter(_pulse.value),
                          child: Center(
                            child: ScaleTransition(
                              scale: logo,
                              child: Container(
                                width: 112,
                                height: 112,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: kBrand,
                                  boxShadow: [
                                    BoxShadow(
                                      color: kBrand.withValues(alpha: 0.6),
                                      blurRadius: 40,
                                    ),
                                  ],
                                ),
                                child: const Icon(Icons.navigation,
                                    size: 62, color: Color(0xFF0B1630)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    FadeTransition(
                      opacity: text,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0, 0.4), end: Offset.zero)
                            .animate(text),
                        child: const Text(
                          'طيز',
                          textDirection: TextDirection.rtl,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 64,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FadeTransition(
                      opacity: tag,
                      child: Text(
                        tr('دليلك الذكي في شوارع بغداد', 'Your smart guide to Baghdad roads'),
                        style: const TextStyle(color: Colors.white70, fontSize: 17),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 36,
                child: FadeTransition(
                  opacity: tag,
                  child: const Text(
                    'Ai Cell',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white38, fontSize: 13, letterSpacing: 2),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Expanding rings, like sound waves, around the logo.
class _WavesPainter extends CustomPainter {
  final double t;
  _WavesPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1.0;
      final r = 56 + p * 54;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - p) + 0.5
          ..color = kBrand.withValues(alpha: (1 - p) * 0.55),
      );
    }
  }

  @override
  bool shouldRepaint(_WavesPainter old) => old.t != t;
}

/// A few curved "roads" drawing themselves across the background.
class _RoadsPainter extends CustomPainter {
  final Animation<double> anim;
  _RoadsPainter(this.anim) : super(repaint: anim);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paths = <Path>[
      Path()
        ..moveTo(-20, h * 0.18)
        ..cubicTo(w * 0.3, h * 0.05, w * 0.6, h * 0.35, w + 20, h * 0.22),
      Path()
        ..moveTo(-20, h * 0.82)
        ..cubicTo(w * 0.35, h * 0.95, w * 0.55, h * 0.62, w + 20, h * 0.78),
      Path()
        ..moveTo(w * 0.15, h + 20)
        ..cubicTo(w * 0.2, h * 0.6, w * 0.05, h * 0.3, w * 0.25, -20),
      Path()
        ..moveTo(w * 0.85, -20)
        ..cubicTo(w * 0.8, h * 0.4, w * 0.98, h * 0.7, w * 0.78, h + 20),
    ];
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 6
      ..color = Colors.white.withValues(alpha: 0.06);
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = kBrand.withValues(alpha: 0.25);
    final progress = Curves.easeInOut.transform(anim.value);
    for (final p in paths) {
      for (final m in p.computeMetrics()) {
        final part = m.extractPath(0, m.length * progress);
        canvas.drawPath(part, paint);
        // Dashed centre line.
        for (var d = 0.0; d < m.length * progress; d += 26) {
          canvas.drawPath(m.extractPath(d, math.min(d + 12, m.length * progress)), dash);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_RoadsPainter old) => false;
}
