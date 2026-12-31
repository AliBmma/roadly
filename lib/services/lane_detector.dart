import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';

/// A lane line in the processing image: x = a * y + b.
class LaneLine {
  final double a, b;
  const LaneLine(this.a, this.b);
  double xAt(double y) => a * y + b;
}

/// A kerb / road edge line and which side of it the road is on.
class RoadEdge {
  final LaneLine line;
  final bool roadOnLeft; // asphalt (darker side) is left of the line
  final int votes;
  const RoadEdge(this.line, this.roadOnLeft, this.votes);
}

class LaneResult {
  final int width, height; // processing image (portrait)
  final int roiTop; // first row searched (just under the horizon)
  final LaneLine? left, right;
  final bool converging; // lines meet on the road ahead → lanes merge
  /// Every lane line found in this frame (also the lanes further out).
  final List<LaneLine> all;
  /// Edges of the road surface itself (works without lane markings).
  final LaneLine? roadLeft, roadRight;
  /// Kerbs / road edges found this frame, strongest first.
  final List<RoadEdge> edges;
  const LaneResult(this.width, this.height, this.roiTop, this.left, this.right,
      this.converging,
      [this.all = const [], this.roadLeft, this.roadRight, this.edges = const []]);
}

/// Finds painted lane lines in camera frames (pure Dart, small image):
/// bright thin marks on darker asphalt → Hough vote → nearest line on each
/// side of the car, smoothed over frames.
class LaneDetector {
  static const _pw = 144; // processing width (portrait)
  LaneLine? _l, _r, _rl, _rr;
  DateTime _roadSeen = DateTime(2000);

  /// Kerbs and road edges: long strong edges below the horizon (Sobel +
  /// Hough). The road is the darker side (asphalt vs kerb / pavement).
  /// Works at night and without lane markings.
  List<RoadEdge> _kerbEdges(Uint8List g, int pw, int ph, int y0, int yBot) {
    double at(int x, int y) => g[y * pw + x].toDouble();
    final mags = <double>[];
    final px = <int>[], py = <int>[], pm = <double>[];
    for (var y = math.max(1, y0); y < yBot; y++) {
      for (var x = 1; x < pw - 1; x++) {
        final gx = (at(x + 1, y - 1) + 2 * at(x + 1, y) + at(x + 1, y + 1)) -
            (at(x - 1, y - 1) + 2 * at(x - 1, y) + at(x - 1, y + 1));
        final gy = (at(x - 1, y + 1) + 2 * at(x, y + 1) + at(x + 1, y + 1)) -
            (at(x - 1, y - 1) + 2 * at(x, y - 1) + at(x + 1, y - 1));
        final m = math.sqrt(gx * gx + gy * gy);
        mags.add(m);
        if (gx.abs() > 0.4 * gy.abs()) {
          px.add(x);
          py.add(y);
          pm.add(m);
        }
      }
    }
    if (mags.isEmpty) return const [];
    final sorted = List<double>.from(mags)..sort();
    final th = math.max(25.0, sorted[(sorted.length * 0.85).floor()]);
    const ns = 81;
    final nb = (3 * pw / 2).ceil();
    final acc = Int32List(ns * nb);
    for (var j = 0; j < px.length; j++) {
      if (pm[j] < th) continue;
      for (var s = 0; s < ns; s++) {
        final a = -3 + s * 0.075;
        final b = ((px[j] + a * (yBot - py[j]) + pw) / 2).floor();
        if (b >= 0 && b < nb) acc[s * nb + b]++;
      }
    }
    final minV = 0.3 * (yBot - y0);
    final cands = <(int, LaneLine)>[];
    for (var s = 0; s < ns; s++) {
      for (var b = 1; b < nb - 1; b++) {
        final v = acc[s * nb + b];
        if (v < minV || v < acc[s * nb + b - 1] || v < acc[s * nb + b + 1]) continue;
        if (s > 0 && v < acc[(s - 1) * nb + b]) continue;
        if (s < ns - 1 && v < acc[(s + 1) * nb + b]) continue;
        final a = -3 + s * 0.075;
        final xb = b * 2 + 1 - pw;
        cands.add((v, LaneLine(a, xb - a * yBot)));
      }
    }
    cands.sort((p, q) => q.$1.compareTo(p.$1));
    final out = <RoadEdge>[];
    for (final (v, ln) in cands) {
      if (out.any((o) =>
          (o.line.xAt(yBot.toDouble()) - ln.xAt(yBot.toDouble())).abs() < 6 &&
          (o.line.xAt(y0.toDouble()) - ln.xAt(y0.toDouble())).abs() < 4)) {
        continue;
      }
      var l = 0.0, r = 0.0, k = 0;
      for (var y = y0 + 2; y < yBot; y += 2) {
        final x = ln.xAt(y.toDouble()).round();
        if (x < 7 || x >= pw - 7) continue;
        for (var d = 2; d < 6; d++) {
          l += at(x - d, y);
          r += at(x + d, y);
        }
        k += 4;
      }
      if (k < 16) continue;
      l /= k;
      r /= k;
      if ((l - r).abs() < 8) continue;
      // The car is ON the road, so the road is on the side of the edge that
      // faces the bottom-centre of the image (works by day and night; the
      // darker-side rule failed where asphalt is lighter than the pavement).
      final xb = ln.xAt(yBot.toDouble());
      if ((xb - pw / 2).abs() < pw * 0.08) continue; // runs into our own path
      out.add(RoadEdge(ln, xb > pw / 2, v));
      if (out.length >= 4) break;
    }
    return out;
  }

  /// Road surface: colour of the patch just in front of the car, then scan
  /// each row sideways until the surface ends (kerb, sand, wall, parked
  /// cars). Thin bright lane marks are skipped. Fits a line to each side.
  (LaneLine?, LaneLine?) _roadEdges(
      Uint8List g, int pw, int ph, int y0, int yBot) {
    var sum = 0.0, sum2 = 0.0, n = 0;
    for (var y = yBot - 6; y <= yBot; y++) {
      for (var x = (pw * 0.4).round(); x < (pw * 0.6).round(); x++) {
        final v = g[y * pw + x].toDouble();
        sum += v;
        sum2 += v * v;
        n++;
      }
    }
    if (n == 0) return (null, null);
    final mu = sum / n;
    final sd = math.sqrt(math.max(0, sum2 / n - mu * mu));
    final thr = math.max(22.0, 2.5 * sd);
    bool road(int x, int y) => (g[y * pw + x] - mu).abs() < thr;
    int? scan(int y, int x0, int dir) {
      var x = x0;
      while (x > 1 && x < pw - 2) {
        x += dir;
        if (road(x, y)) continue;
        // Off-road pixel: a thin mark if the surface comes back within 6 px.
        var back = -1;
        for (var k = 1; k <= 6; k++) {
          final xx = x + dir * k;
          if (xx <= 1 || xx >= pw - 2) break;
          if (road(xx, y) && road(xx + dir, y) && road(xx + 2 * dir, y)) {
            back = xx;
            break;
          }
        }
        if (back < 0) return x;
        x = back;
      }
      return null; // surface reaches the image edge
    }

    final ly = <double>[], lx = <double>[], ry = <double>[], rx = <double>[];
    var cx = pw ~/ 2;
    for (var y = yBot; y > y0; y -= 2) {
      if (!road(cx, y)) break; // something in front (car) – stop here
      final l = scan(y, cx, -1), r = scan(y, cx, 1);
      if (l != null) {
        ly.add(y.toDouble());
        lx.add(l.toDouble());
      }
      if (r != null) {
        ry.add(y.toDouble());
        rx.add(r.toDouble());
      }
      if (l != null && r != null) cx = (l + r) ~/ 2;
    }
    LaneLine? fit(List<double> ys, List<double> xs) {
      if (ys.length < 8) return null;
      LaneLine? once(List<int> idx) {
        var sy = 0.0, sx = 0.0, syy = 0.0, sxy = 0.0;
        for (final i in idx) {
          sy += ys[i];
          sx += xs[i];
          syy += ys[i] * ys[i];
          sxy += ys[i] * xs[i];
        }
        final m = idx.length.toDouble();
        final den = m * syy - sy * sy;
        if (den.abs() < 1e-6) return null;
        final a = (m * sxy - sy * sx) / den;
        return LaneLine(a, (sx - a * sy) / m);
      }

      var idx = List<int>.generate(ys.length, (i) => i);
      var ln = once(idx);
      if (ln == null) return null;
      idx = idx.where((i) => (ln!.xAt(ys[i]) - xs[i]).abs() < 6).toList();
      if (idx.length < 8) return null;
      ln = once(idx);
      if (ln == null || ln.a.abs() > 4) return null;
      return ln;
    }

    return (fit(ly, lx), fit(ry, rx));
  }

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
    // Stop above the dashboard: a strong horizontal edge across most of the
    // picture below the road (otherwise its edge is taken for a kerb).
    var yBot = (ph * 0.96).round();
    for (var y = math.max(y0 + 6, (ph * 0.45).round()); y < yBot - 1; y++) {
      var strong = 0;
      for (var x = 2; x < pw - 2; x += 2) {
        if ((g[(y + 1) * pw + x] - g[(y - 1) * pw + x]).abs() > 28) strong++;
      }
      if (strong > pw * 0.4) {
        yBot = y - 2;
        break;
      }
    }
    if (yBot - y0 < 8) return null;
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
    final edges = _kerbEdges(g, pw, ph, y0, yBot);
    // For the outline: nearest edge with the road on its right (left kerb)
    // and nearest with the road on its left (right kerb).
    LaneLine? pick(bool roadOnLeft) {
      for (final e in edges) {
        if (e.roadOnLeft == roadOnLeft) return e.line;
      }
      return null;
    }
    final rl = pick(false), rr = pick(true);
    LaneLine? soft(LaneLine? old, LaneLine? fresh) {
      if (fresh == null) return old;
      if (old == null || now.difference(_roadSeen).inMilliseconds > 900) {
        return fresh;
      }
      return LaneLine(old.a + (fresh.a - old.a) * 0.3, old.b + (fresh.b - old.b) * 0.3);
    }
    _rl = soft(_rl, rl);
    _rr = soft(_rr, rr);
    if (rl != null || rr != null) _roadSeen = now;
    if (now.difference(_roadSeen).inMilliseconds > 1200) {
      _rl = null;
      _rr = null;
    }
    return LaneResult(pw, ph, y0, l, r, converging, all, _rl, _rr, edges);
  }
}
