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

  /// Destination flag pin.
  static Future<Uint8List> destination() =>
      emojiPin('🏁', 0xFF33CCFF, size: 104);
}
