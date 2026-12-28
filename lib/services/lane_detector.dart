import 'dart:typed_data';

import 'package:camera/camera.dart';

/// A lane line in the processing image: x = a * y + b.
class LaneLine {
  final double a, b;
  const LaneLine(this.a, this.b);
  double xAt(double y) => a * y + b;
}

class LaneResult {
  final int width, height; // processing image (portrait)
  final int roiTop; // first row searched (just under the horizon)
  final LaneLine? left, right;
  final bool converging; // lines meet on the road ahead → lanes merge
  /// Every lane line found in this frame (also the lanes further out).
  final List<LaneLine> all;
  const LaneResult(this.width, this.height, this.roiTop, this.left, this.right,
      this.converging, [this.all = const []]);
}

/// Finds painted lane lines in camera frames (pure Dart, small image):
/// bright thin marks on darker asphalt → Hough vote → nearest line on each
/// side of the car, smoothed over frames.
class LaneDetector {
  static const _pw = 144; // processing width (portrait)
  LaneLine? _l, _r;
  DateTime _lSeen = DateTime(2000), _rSeen = DateTime(2000);

  static final List<double> _slopes = [
    for (var i = 0; i < 36; i++) -3.0 + i * 0.075, // left lines (a < 0)
    for (var i = 0; i < 36; i++) 0.3 + i * 0.075, // right lines (a > 0)
  ];

  LaneResult? process(CameraImage img, int sensorOrientation, double horizonFrac) {
    if (img.planes.isEmpty) return null;
    final plane = img.planes[0];
    final bytes = plane.bytes;
    final stride = plane.bytesPerRow;
    final bgra = img.format.group == ImageFormatGroup.bgra8888;
    final iw = img.width, ih = img.height;
    final rotated = sensorOrientation == 90 || sensorOrientation == 270;
    final fullW = rotated ? ih : iw; // portrait size
    final fullH = rotated ? iw : ih;
    final step = fullW / _pw;
    final ph = (fullH / step).floor();
    final pw = _pw;
    final g = Uint8List(pw * ph);
    for (var v = 0; v < ph; v++) {
      final yy = (v * step).floor();
      for (var u = 0; u < pw; u++) {
        final xx = (u * step).floor();
        int sx, sy;
        switch (sensorOrientation) {
          case 90:
            sx = yy;
            sy = ih - 1 - xx;
            break;
          case 270:
            sx = iw - 1 - yy;
            sy = xx;
            break;
          case 180:
            sx = iw - 1 - xx;
            sy = ih - 1 - yy;
            break;
          default:
            sx = xx;
            sy = yy;
        }
        if (sx < 0 || sy < 0 || sx >= iw || sy >= ih) continue;
        final i = bgra ? sy * stride + sx * 4 + 1 : sy * stride + sx;
        if (i < bytes.length) g[v * pw + u] = bytes[i];
      }
    }

    // Bright, thin marks on each row below the horizon.
    final y0 = (horizonFrac.clamp(0.3, 0.75) * ph).round() + 3;
    final yBot = (ph * 0.96).round();
    final px = <int>[], py = <int>[];
    for (var y = y0; y < yBot; y++) {
      final k = 1 + (3 * (y - y0) / (yBot - y0)).round();
      final row = y * pw;
      for (var x = k; x < pw - k; x++) {
        final c = g[row + x];
        if (c < 110) continue;
        if (c - g[row + x - k] > 22 && c - g[row + x + k] > 22) {
          px.add(x);
          py.add(y);
        }
      }
      if (px.length > 3000) break;
    }

    // Hough on (slope, x at the bottom row).
    const bin = 3;
    final nb = (3 * pw / bin).ceil();
    final acc = Int32List(_slopes.length * nb);
    for (var j = 0; j < px.length; j++) {
      final x = px[j], y = py[j];
      for (var s = 0; s < _slopes.length; s++) {
        final xb = x + _slopes[s] * (yBot - y) + pw;
        final b = (xb / bin).floor();
        if (b >= 0 && b < nb) acc[s * nb + b]++;
      }
    }
    final minVotes = 10 + ((yBot - y0) * 0.08).round();
    LaneLine? best(bool left) {
      var bestScore = 0.0;
      LaneLine? line;
      for (var s = 0; s < _slopes.length; s++) {
        final a = _slopes[s];
        if (left != (a < 0)) continue;
        for (var b = 0; b < nb; b++) {
          final votes = acc[s * nb + b];
          if (votes < minVotes) continue;
          final xb = b * bin + bin / 2 - pw;
          if (left && (xb < -0.2 * pw || xb > 0.62 * pw)) continue;
          if (!left && (xb < 0.38 * pw || xb > 1.2 * pw)) continue;
          final score = votes * (1 - 0.6 * (xb - pw / 2).abs() / pw);
          if (score > bestScore) {
            bestScore = score;
            line = LaneLine(a, xb - a * yBot);
          }
        }
      }
      return line;
    }

    final now = DateTime.now();
    LaneLine? blend(LaneLine? old, LaneLine? fresh, DateTime seen) {
      if (fresh == null) return old;
      if (old == null || now.difference(seen).inMilliseconds > 700) return fresh;
      return LaneLine(old.a + (fresh.a - old.a) * 0.35, old.b + (fresh.b - old.b) * 0.35);
    }

    final nl = best(true), nr = best(false);

    // All lines: local peaks, strongest first, that point at the same
    // vanishing point as the two nearest lines.
    final all = <LaneLine>[];
    if (nl != null && nr != null && (nl.a - nr.a).abs() > 1e-3) {
      final yv = (nr.b - nl.b) / (nl.a - nr.a);
      final xv = nl.xAt(yv);
      final cands = <(int, LaneLine)>[];
      for (var s = 0; s < _slopes.length; s++) {
        for (var b = 1; b < nb - 1; b++) {
          final v = acc[s * nb + b];
          if (v < minVotes) continue;
          if (v < acc[s * nb + b - 1] || v < acc[s * nb + b + 1]) continue;
          if (s > 0 && v < acc[(s - 1) * nb + b]) continue;
          if (s < _slopes.length - 1 && v < acc[(s + 1) * nb + b]) continue;
          final a = _slopes[s];
          final xb = b * bin + bin / 2 - pw;
          final ln = LaneLine(a, xb - a * yBot);
          if ((ln.xAt(yv) - xv).abs() > 0.15 * pw) continue;
          cands.add((v, ln));
        }
      }
      cands.sort((x, y) => y.$1.compareTo(x.$1));
      for (final (_, ln) in cands) {
        final ok = all.every((o) =>
            (o.xAt(yBot.toDouble()) - ln.xAt(yBot.toDouble())).abs() > 10 &&
            (o.xAt(y0.toDouble()) - ln.xAt(y0.toDouble())).abs() > 3);
        if (ok) all.add(ln);
        if (all.length >= 7) break;
      }
    }
    _l = blend(_l, nl, _lSeen);
    _r = blend(_r, nr, _rSeen);
    if (nl != null) _lSeen = now;
    if (nr != null) _rSeen = now;
    if (now.difference(_lSeen).inMilliseconds > 900) _l = null;
    if (now.difference(_rSeen).inMilliseconds > 900) _r = null;

    var converging = false;
    final l = _l, r = _r;
    if (l != null && r != null && (l.a - r.a).abs() > 1e-3) {
      final yv = (r.b - l.b) / (l.a - r.a);
      converging = yv > y0 + 0.2 * (yBot - y0) && yv < ph;
    }
    return LaneResult(pw, ph, y0, l, r, converging, all);
  }
}
