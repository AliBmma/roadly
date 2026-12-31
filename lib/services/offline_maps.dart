import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

/// Downloads the Baghdad map (style + tiles) so it shows without internet.
///
/// Made fast by splitting the work:
///  1. all of Baghdad up to zoom 14, together with the style (small: the map
///     already works offline after this);
///  2. full street detail (zoom 15–16) for the city, in four parts that
///     download at the same time.
/// Parts already downloaded are kept, so a stopped download resumes.
class OfflineMaps {
  static const regionId = 'baghdad';
  static const _style = MapboxStyles.STANDARD;
  // Greater Baghdad.
  static const _w = 44.10, _s = 33.12, _e = 44.65, _n = 33.55;
  // The built-up city, where full street detail matters.
  static const _cw = 44.22, _cs = 33.20, _ce = 44.52, _cn = 33.45;

  static Map<String, Object?> _box(double w, double s, double e, double n) => {
        'type': 'Polygon',
        'coordinates': [
          [
            [w, s],
            [e, s],
            [e, n],
            [w, n],
            [w, s],
          ]
        ],
      };

  /// The four detail parts of the city: ids and boxes.
  static List<(String, Map<String, Object?>)> get _detailParts {
    const mx = (_cw + _ce) / 2, my = (_cs + _cn) / 2;
    return [
      ('$regionId-d0', _box(_cw, _cs, mx, my)),
      ('$regionId-d1', _box(mx, _cs, _ce, my)),
      ('$regionId-d2', _box(_cw, my, mx, _cn)),
      ('$regionId-d3', _box(mx, my, _ce, _cn)),
    ];
  }

  static List<String> get _allIds => [regionId, for (final p in _detailParts) p.$1];

  /// Size in bytes of the downloaded map, or null if not downloaded.
  static Future<int?> downloadedSize() async {
    try {
      final store = await TileStore.createDefault();
      var total = 0;
      var baseDone = false;
      for (final r in await store.allTileRegions()) {
        if (!_allIds.contains(r.id)) continue;
        total += r.completedResourceSize;
        if (r.id == regionId &&
            r.completedResourceCount >= r.requiredResourceCount &&
            r.requiredResourceCount > 0) {
          baseDone = true;
        }
      }
      return baseDone ? total : null;
    } catch (_) {}
    return null;
  }

  /// Downloads everything; [onProgress] gets 0..1 and bytes so far.
  static Future<int> download(void Function(double, int) onProgress) async {
    final offline = await OfflineManager.create();
    final store = await TileStore.createDefault();

    // Progress: the base part is the first 25 %, the city detail the rest.
    final required = <String, int>{}, done = <String, int>{}, bytes = <String, int>{};
    var detail = false;
    void report() {
      double part(bool details) {
        var r = 0, d = 0;
        for (final id in required.keys) {
          if ((id != regionId) == details) {
            r += required[id]!;
            d += done[id] ?? 0;
          }
        }
        return r == 0 ? 0 : (d / r).clamp(0.0, 1.0);
      }
      final b = bytes.values.fold<int>(0, (a, b) => a + b);
      onProgress(detail ? 0.25 + 0.75 * part(true) : 0.25 * part(false), b);
    }

    Future<TileRegion> load(
        String id, Map<String, Object?> geometry, int minZoom, int maxZoom) {
      return store.loadTileRegion(
        id,
        TileRegionLoadOptions(
          geometry: geometry,
          descriptorsOptions: [
            TilesetDescriptorOptions(styleURI: _style, minZoom: minZoom, maxZoom: maxZoom),
          ],
          acceptExpired: true,
          networkRestriction: NetworkRestriction.NONE,
        ),
        (p) {
          required[id] = p.requiredResourceCount;
          done[id] = p.completedResourceCount;
          bytes[id] = p.completedResourceSize;
          report();
        },
      );
    }

    // Style (fonts, icons) and the whole area up to zoom 14, at the same time.
    await Future.wait([
      offline.loadStylePack(
          _style,
          StylePackLoadOptions(
              glyphsRasterizationMode:
                  GlyphsRasterizationMode.IDEOGRAPHS_RASTERIZED_LOCALLY,
              acceptExpired: true),
          null),
      load(regionId, _box(_w, _s, _e, _n), 0, 14),
    ]);

    // Full street detail for the city: four parts in parallel.
    detail = true;
    await Future.wait([
      for (final part in _detailParts) load(part.$1, part.$2, 15, 16),
    ]);
    return (await downloadedSize()) ?? bytes.values.fold<int>(0, (a, b) => a + b);
  }

  static Future<void> remove() async {
    try {
      final store = await TileStore.createDefault();
      for (final id in _allIds) {
        await store.removeRegion(id);
      }
      final offline = await OfflineManager.create();
      await offline.removeStylePack(_style);
    } catch (_) {}
  }
}
