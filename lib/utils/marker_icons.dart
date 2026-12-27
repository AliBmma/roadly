import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Draws round "pin" icons with an emoji inside, returned as PNG bytes for
/// Mapbox point annotations. Results are cached.
class MarkerIcons {
  static final Map<String, Uint8List> _cache = {};

  static Future<Uint8List> emojiPin(String emoji, int argb,
      {double size = 96}) async {
    final key = '$emoji-$argb-$size';
    final cached = _cache[key];
    if (cached != null) return cached;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final r = size / 2;
    final center = Offset(r, r);

    canvas.drawCircle(
        center.translate(0, 3), r - 4, Paint()..color = const Color(0x55000000));
    canvas.drawCircle(center, r - 4, Paint()..color = Colors.white);
    canvas.drawCircle(center, r - 10, Paint()..color = Color(argb));

    final tp = TextPainter(
      text: TextSpan(text: emoji, style: TextStyle(fontSize: size * 0.42)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));

    final image =
        await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final bytes = data!.buffer.asUint8List();
    _cache[key] = bytes;
    return bytes;
  }

  /// Navigation arrow for "my location": points up (north); the map
  /// rotates it to the direction of travel.
  static Future<Uint8List> navArrow({double size = 132}) async {
    const key = 'nav-arrow';
    final cached = _cache[key];
    if (cached != null) return cached;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final s = size;
    Path arrow() => Path()
      ..moveTo(s * 0.50, s * 0.10) // tip
      ..lineTo(s * 0.80, s * 0.84)
      ..lineTo(s * 0.50, s * 0.68)
      ..lineTo(s * 0.20, s * 0.84)
      ..close();

    // Soft shadow
    canvas.drawPath(
      arrow().shift(Offset(0, s * 0.03)),
      Paint()
        ..color = const Color(0x66000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    // White outline
    canvas.drawPath(
      arrow(),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.075
        ..strokeJoin = StrokeJoin.round,
    );
    // Blue body with a lighter left half for a 3D look
    canvas.drawPath(arrow(), Paint()..color = const Color(0xFF1E6FE0));
    canvas.drawPath(
      Path()
        ..moveTo(s * 0.50, s * 0.10)
        ..lineTo(s * 0.50, s * 0.68)
        ..lineTo(s * 0.20, s * 0.84)
        ..close(),
      Paint()..color = const Color(0xFF4A9BFF),
    );

    final image = await recorder.endRecording().toImage(s.toInt(), s.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final bytes = data!.buffer.asUint8List();
    _cache[key] = bytes;
    return bytes;
  }

  /// Top-down car marker (points up / north), an original simple design.
  static Future<Uint8List> car({double size = 140}) async {
    const key = 'car-marker';
    final cached = _cache[key];
    if (cached != null) return cached;
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder);
    final s = size;
    final w = s * 0.46, h = s * 0.84;
    final left = (s - w) / 2, top = (s - h) / 2;
    final body = RRect.fromRectAndCorners(
      Rect.fromLTWH(left, top, w, h),
      topLeft: Radius.circular(w * 0.42),
      topRight: Radius.circular(w * 0.42),
      bottomLeft: Radius.circular(w * 0.3),
      bottomRight: Radius.circular(w * 0.3),
    );
    // Shadow
    c.drawRRect(
        body.shift(Offset(0, s * 0.03)),
        Paint()
          ..color = const Color(0x66000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    // Wheels
    final wheel = Paint()..color = const Color(0xFF1B1B1F);
    for (final y in [top + h * 0.2, top + h * 0.7]) {
      c.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(left - w * 0.08, y, w * 0.14, h * 0.17),
              Radius.circular(w * 0.05)),
          wheel);
      c.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(left + w * 0.94, y, w * 0.14, h * 0.17),
              Radius.circular(w * 0.05)),
          wheel);
    }
    // Body with outline
    c.drawRRect(body, Paint()..color = const Color(0xFF1E6FE0));
    c.drawRRect(
        body,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.025);
    // Windshield, roof, rear window
    final glass = Paint()..color = const Color(0xFF16233A);
    c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(left + w * 0.14, top + h * 0.2, w * 0.72, h * 0.17),
            Radius.circular(w * 0.12)),
        glass);
    c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(left + w * 0.16, top + h * 0.4, w * 0.68, h * 0.26),
            Radius.circular(w * 0.1)),
        Paint()..color = const Color(0xFF3D8BFF));
    c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(left + w * 0.18, top + h * 0.69, w * 0.64, h * 0.11),
            Radius.circular(w * 0.1)),
        glass);
    // Headlights
    final light = Paint()..color = const Color(0xFFFFF3B0);
    c.drawCircle(Offset(left + w * 0.22, top + h * 0.06), w * 0.07, light);
    c.drawCircle(Offset(left + w * 0.78, top + h * 0.06), w * 0.07, light);
    final image = await recorder.endRecording().toImage(s.toInt(), s.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final bytes = data!.buffer.asUint8List();
    _cache[key] = bytes;
    return bytes;
  }

  /// Destination flag pin.
  /// Arrow head (points up = along the route) for the turn arrow on the map.
  static Future<Uint8List> turnHead({double size = 96}) async {
    const key = 'turnHead';
    final cached = _cache[key];
    if (cached != null) return cached;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final path = Path()
      ..moveTo(size / 2, 6)
      ..lineTo(size - 8, size - 14)
      ..lineTo(size / 2, size - 30)
      ..lineTo(8, size - 14)
      ..close();
    canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF0E1424)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8
          ..strokeJoin = StrokeJoin.round);
    canvas.drawPath(path, Paint()..color = Colors.white);
    final image =
        await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return _cache[key] = data!.buffer.asUint8List();
  }

  static Future<Uint8List> destination() =>
      emojiPin('🏁', 0xFFE53935, size: 104);
}
