import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

/// Downloads the Baghdad map (style + tiles) so it shows without internet.
class OfflineMaps {
  static const regionId = 'baghdad';
  static const _style = MapboxStyles.STANDARD;
  // Same area as the search (Baghdad).
  static const _w = 44.10, _s = 33.12, _e = 44.65, _n = 33.55;

  static Map<String, Object?> get _geometry => {
        'type': 'Polygon',
        'coordinates': [
          [
            [_w, _s],
            [_e, _s],
            [_e, _n],
            [_w, _n],
            [_w, _s],
          ]
        ],
      };

  /// Size in bytes of the downloaded region, or null if not downloaded.
  static Future<int?> downloadedSize() async {
    try {
      final store = await TileStore.createDefault();
      for (final r in await store.allTileRegions()) {
        if (r.id == regionId &&
            r.completedResourceCount >= r.requiredResourceCount &&
            r.requiredResourceCount > 0) {
          return r.completedResourceSize;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Downloads everything; [onProgress] gets 0..1 and bytes so far.
  static Future<int> download(void Function(double, int) onProgress) async {
    final offline = await OfflineManager.create();
    await offline.loadStylePack(
        _style,
        StylePackLoadOptions(
            glyphsRasterizationMode:
                GlyphsRasterizationMode.IDEOGRAPHS_RASTERIZED_LOCALLY,
            acceptExpired: false),
        null);
    final store = await TileStore.createDefault();
    Future<TileRegion> load(List<String>? tilesets) => store.loadTileRegion(
          regionId,
          TileRegionLoadOptions(
            geometry: _geometry,
            descriptorsOptions: [
              TilesetDescriptorOptions(
                  styleURI: _style, minZoom: 0, maxZoom: 16, tilesets: tilesets),
            ],
            acceptExpired: true,
            networkRestriction: NetworkRestriction.NONE,
          ),
          (p) {
            final total = p.requiredResourceCount;
            onProgress(total == 0 ? 0 : p.completedResourceCount / total,
                p.completedResourceSize);
          },
        );
    TileRegion r;
    try {
      // Also the streets tileset used for the taller 3D buildings.
      r = await load(['mapbox://mapbox.mapbox-streets-v8']);
    } catch (_) {
      r = await load(null);
    }
    return r.completedResourceSize;
  }

  static Future<void> remove() async {
    try {
      final store = await TileStore.createDefault();
      await store.removeRegion(regionId);
      final offline = await OfflineManager.create();
      await offline.removeStylePack(_style);
    } catch (_) {}
  }
}
