import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n.dart';

/// Simple, clean launch screen for ودّيني (Waddini): logo and name on a
/// light background with a short smooth animation, then the map.
class SplashScreen extends StatefulWidget {
  final Widget next;
  const SplashScreen({super.key, required this.next});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100))
    ..forward();
  Timer? _timer;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 1700), _go);
  }

  void _go() {
    if (_left || !mounted) return;
    _left = true;
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 450),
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

  @override
  Widget build(BuildContext context) {
    final logo = CurvedAnimation(
        parent: _c, curve: const Interval(0, 0.6, curve: Curves.easeOutBack));
    final name = CurvedAnimation(
        parent: _c, curve: const Interval(0.3, 0.8, curve: Curves.easeOut));
    final tag = CurvedAnimation(
        parent: _c, curve: const Interval(0.55, 1, curve: Curves.easeOut));

    return Scaffold(
      backgroundColor: Colors.white,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _go,
        child: SizedBox.expand(
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ScaleTransition(
                      scale: Tween(begin: 0.7, end: 1.0).animate(logo),
                      child: FadeTransition(
                        opacity: logo,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(30),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x332F80ED),
                                blurRadius: 30,
                                offset: Offset(0, 12),
                              ),
                            ],
                          ),
                          child: Image.asset('assets/icon/logo.png',
                              width: 120, height: 120),
                        ),
                      ),
                    ),
                    const SizedBox(height: 26),
                    FadeTransition(
                      opacity: name,
                      child: SlideTransition(
                        position: Tween(
                                begin: const Offset(0, 0.25), end: Offset.zero)
                            .animate(name),
                        child: const Text(
                          'ودّيني',
                          textDirection: TextDirection.rtl,
                          style: TextStyle(
                            fontSize: 46,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF14213D),
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    FadeTransition(
                      opacity: tag,
                      child: Text(
                        tr('دليلك في شوارع بغداد', 'Waddini · your way around Baghdad'),
                        style: const TextStyle(
                            fontSize: 16, color: Color(0xFF6B7280)),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 34,
                child: FadeTransition(
                  opacity: tag,
                  child: const Text(
                    'Ai Cell',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Color(0xFFB0B7C3),
                        fontSize: 12,
                        letterSpacing: 2),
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
