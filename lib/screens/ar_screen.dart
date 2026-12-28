import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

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
  const ArInfo({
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

class _ArScreenState extends State<ArScreen> with WidgetsBindingObserver {
  CameraController? _cam;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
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
            builder: (context, i, _) => _Hud(info: i),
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
  const _Hud({required this.info});

  @override
  Widget build(BuildContext context) {
    final over =
        info.limitKmh != null && info.speedKmh > info.limitKmh! + info.tolerance;
    final arrive = info.type == 'arrive';
    return Stack(
      children: [
        // Direction drawn on the road in front of the car.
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
