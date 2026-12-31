import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:geolocator/geolocator.dart' as geo;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../config.dart';
import '../l10n.dart';
import '../services/favorites.dart';
import 'ar_screen.dart';
import '../settings.dart';
import 'settings_screen.dart';
import '../models/nav_route.dart';
import '../models/report.dart';
import '../services/car_bridge.dart';
import '../services/directions_service.dart';
import '../services/local_places.dart';
import '../services/navigation_engine.dart';
import '../services/reports_service.dart';
import '../services/search_service.dart';
import '../services/voice_service.dart';
import '../utils/categories.dart';
import '../utils/format.dart';
import '../utils/geo.dart' show LatLng, bearing, haversine, offsetPoint;
import '../utils/marker_icons.dart';
import '../widgets/nav_widgets.dart';
import '../widgets/sheets.dart';

enum _Mode { browse, preview, navigating }

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  // Services
  final _directions = DirectionsService();
  final _search = SearchService();
  final _voice = VoiceService();
  final _reports = ReportsService();

  // Map
  MapboxMap? _map;
  PolylineAnnotationManager? _routeLayer;
  PolylineAnnotationManager? _routeLayerB; // double buffer: no flicker
  bool _routeOnA = true;
  PointAnnotationManager? _meLayer; // snapped arrow while navigating
  PointAnnotation? _me;
  LatLng? _meShown;
  double _meRot = 0;
  Timer? _meAnim;
  double _lastTrimAlong = -1e9;
  LatLng? _drivePoint; // where the car is drawn on the road (no side offset)
  double _driveBearing = 0;
  DateTime _lastWrongAlert = DateTime.fromMillisecondsSinceEpoch(0);
  PointAnnotationManager? _reportLayer;
  PointAnnotationManager? _destLayer;
  final Map<String, Report> _annotationReports = {};
  late ViewportState _viewport;
  bool _following = true;

  // Location
  StreamSubscription<geo.Position>? _posSub;
  geo.Position? _pos;
  bool _loadedReports = false;

  // Routing
  _Mode _mode = _Mode.browse;
  Place? _destination;
  List<NavRoute> _routes = [];
  int _selected = 0;
  bool _loadingRoute = false;
  final List<Place> _recent = [];

  // Navigation
  NavigationEngine? _engine;
  NavProgress? _progress;
  bool _rerouting = false;
  DateTime _lastReroute = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _fasterRouteTimer;
  Report? _alertReport;
  double _alertDistance = 0;
  final Set<String> _alerted = {};
  Report? _confirmReport;
  Timer? _confirmTimer;

  /// Heading is only trustworthy while actually moving.
  double? get _heading {
    final p = _pos;
    if (p == null || p.speed < 3 || p.heading < 0) return null;
    return p.heading;
  }

  LatLng? get _here =>
      _pos == null ? null : LatLng(_pos!.latitude, _pos!.longitude);

  @override
  void initState() {
    super.initState();
    _viewport = CameraViewportState(
      center: Point(
          coordinates: Position(AppConfig.defaultLng, AppConfig.defaultLat)),
      zoom: 12,
    );
    _voice.init();
    CarBridge.onStopFromCar = () {
      if (_mode == _Mode.navigating) _stopNavigation();
    };
    CarBridge.init();
    _voice.muted = !AppSettings.voice;
    AppSettings.changes.addListener(_onSettingsChanged);
    LocalPlaces.load(); // offline places of Iraq, loaded in the background
    _reports.addListener(_drawReports);
    _reports.start();
    _startLocation();
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _fasterRouteTimer?.cancel();
    _confirmTimer?.cancel();
    _placesTimer?.cancel();
    _reports.removeListener(_drawReports);
    AppSettings.changes.removeListener(_onSettingsChanged);
    _reports.dispose();
    _voice.stop();
    WakelockPlus.disable();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Location

  Future<void> _startLocation() async {
    if (!await geo.Geolocator.isLocationServiceEnabled()) {
      _toast(tr('شغّل الموقع (GPS) لبدء الملاحة', 'Turn on location (GPS) to navigate'));
    }
    var perm = await geo.Geolocator.checkPermission();
    if (perm == geo.LocationPermission.denied) {
      perm = await geo.Geolocator.requestPermission();
    }
    if (perm == geo.LocationPermission.denied ||
        perm == geo.LocationPermission.deniedForever) {
      _toast(tr('يحتاج التطبيق إذن الموقع للملاحة', 'Location permission is needed for navigation'));
      return;
    }
    await _enablePuck();

    _listenLocation(background: false);
  }

  /// (Re)starts GPS updates. While navigating we run as an Android
  /// foreground service, so turns keep updating with the phone locked or
  /// while you use Android Auto.
  void _listenLocation({required bool background}) {
    _posSub?.cancel();
    final geo.LocationSettings settings = Platform.isIOS
        ? geo.AppleSettings(
            accuracy: geo.LocationAccuracy.bestForNavigation,
            activityType: geo.ActivityType.automotiveNavigation,
            distanceFilter: 0,
            pauseLocationUpdatesAutomatically: false,
            allowBackgroundLocationUpdates: background,
            showBackgroundLocationIndicator: background,
          )
        : geo.AndroidSettings(
      accuracy: geo.LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
      intervalDuration: const Duration(seconds: 1),
      foregroundNotificationConfig: background
          ? const geo.ForegroundNotificationConfig(
              notificationTitle: 'ودّيني · Waddini',
              notificationText: 'الملاحة تعمل · Navigation running',
              notificationChannelName: 'Navigation',
              enableWakeLock: true,
              setOngoing: true,
            )
          : null,
    );
    _posSub = geo.Geolocator.getPositionStream(locationSettings: settings)
        .listen(_onPosition, onError: (Object e) => debugPrint('GPS: $e'));
  }

  Future<void> _enablePuck() async {
    final map = _map;
    if (map == null) return;
    final car = AppSettings.vehicle == Vehicle.car;
    final arrow = car ? null : await _vehicleImage();
    await map.location.updateSettings(LocationComponentSettings(
      enabled: true,
      pulsingEnabled: false,
      puckBearingEnabled: true,
      // GPS course while driving, compass when standing still.
      puckBearing: _puckMode ?? PuckBearing.COURSE,
      locationPuck: car
          // Real 3D car on the map (same model as during a trip).
          ? LocationPuck(
              locationPuck3D: LocationPuck3D(
                modelUri: 'asset://assets/models/taiz_car.glb',
                modelRotation: [0, 0, 0], // model faces north
                modelScale: [_carScale, _carScale, _carScale],
                modelScaleMode: ModelScaleMode.MAP, // real-world size
                modelCastShadows: true,
                modelEmissiveStrength: 0.6,
              ),
            )
          : LocationPuck(
              locationPuck2D: LocationPuck2D(
                topImage: arrow,
                bearingImage: arrow,
              ),
            ),
    ));
  }

  void _onPosition(geo.Position p) {
    final first = _pos == null;
    _pos = p;
    final here = LatLng(p.latitude, p.longitude);

    if (!_loadedReports) {
      _loadedReports = true;
      _reports.loadAround(here);
      // Outside Baghdad: fetch this governorate's places once, for offline search.
      LocalPlaces.ensureAround(here);
    }
    if (first && _mode == _Mode.browse) {
      _recenter(); // start by following the driver
    }

    final engine = _engine;
    if (_mode == _Mode.navigating && engine != null) {
      final prog = engine.update(here,
          accuracy: p.accuracy, speed: p.speed, heading: p.heading);
      _progress = prog;
      _updateTurnArrow(prog);
      if (prog != null) _checkLaneEvents(prog);
      _updateAr(p, prog);

      if (prog.arrived) {
        _onArrived();
        return;
      }
      if (prog.offRoute || prog.wrongWay) _wrongRoadAlert();
      if (prog.offRoute && !_rerouting) {
        _reroute(reason: 'off');
      }
      // Erase the part of the route already driven (every ~10 m).
      if ((prog.distanceAlong - _lastTrimAlong).abs() >= 10) {
        _lastTrimAlong = prog.distanceAlong;
        _drawRoutes(trimFrom: prog.distanceAlong, trimPoint: prog.snapped);
      }
      _placeArrow(prog, p);
      _checkReportsAhead(prog);
    }
    if (_mode == _Mode.browse) _updateBrowseBearing(p);
    if (!first) _followCamera();
    _sendToCar();
    if (mounted) setState(() {});
  }

  Future<Uint8List> _vehicleImage() => AppSettings.vehicle == Vehicle.car
      ? MarkerIcons.car()
      : MarkerIcons.navArrow();

  /// Arrow <-> car while driving.
  void _toggleVehicle() {
    AppSettings.vehicle =
        AppSettings.vehicle == Vehicle.car ? Vehicle.arrow : Vehicle.car;
    AppSettings.save();
  }

  /// Plays the driver's own "wrong road" recording (at most every 20 s).
  void _wrongRoadAlert() {
    if (_voice.muted) return;
    final now = DateTime.now();
    if (now.difference(_lastWrongAlert) < const Duration(seconds: 20)) return;
    _lastWrongAlert = now;
    // Spoken alert; the new route's first instruction follows it.
    _voice.speak(tr('انتبه، أنت على طريق غير صحيح. جارٍ تغيير المسار',
        'Wrong road. Finding a new route.'));
  }

  /// Puts the arrow on the route, on the right-hand side of the road
  /// (Iraq drives on the right), pointing along the road.
  void _placeArrow(NavProgress prog, geo.Position p) {
    final engine = _engine;
    final onRoute = prog.distanceFromRoute < 40 && engine != null;
    if (!onRoute) {
      _drivePoint = null;
      _moveArrow(LatLng(p.latitude, p.longitude), _camBearing);
      return;
    }
    // GPS fixes arrive ~1 s late; move the car ahead along the road by the
    // distance driven in that time so it sits where you really are.
    final speed = p.speed.isFinite ? p.speed : 0.0;
    final lead = speed > 1.5 ? math.min(speed * 1.0, 30.0) : 0.0;
    final (onRoad, roadBearing) = engine.pointAlong(prog.distanceAlong + lead);
    _drivePoint = onRoad;
    _driveBearing = roadBearing;
    // Right-hand side of the road (Iraq drives on the right).
    final target =
        offsetPoint(onRoad, roadBearing + 90, AppSettings.laneOffset);
    _moveArrow(target, roadBearing);
  }

  /// Glides the arrow to [to] over ~0.9 s instead of jumping each second.
  Future<void> _moveArrow(LatLng to, double rot) async {
    final layer = _meLayer;
    if (layer == null) return;
    if (_me == null) {
      if (AppSettings.vehicle == Vehicle.car) await _ensureCar3D(to, rot);
      try {
        _me = await layer.create(PointAnnotationOptions(
          geometry: Point(coordinates: Position(to.lng, to.lat)),
          image: await _vehicleImage(),
          iconSize: 0.55,
          iconRotate: rot,
          // Hidden while the 3D car is shown (kept as a fallback).
          iconOpacity: _car3dReady ? 0 : 1,
        ));
      } catch (e) {
        debugPrint('arrow: $e');
      }
      _meShown = to;
      _meRot = rot;
      return;
    }
    final from = _meShown ?? to;
    final fromRot = _meRot;
    var dRot = ((rot - fromRot + 540) % 360) - 180; // shortest turn
    if (dRot.abs() > 170) dRot = 0; // ignore GPS flips
    _meAnim?.cancel();
    var step = 0;
    const steps = 9;
    _meAnim = Timer.periodic(const Duration(milliseconds: 100), (t) {
      step++;
      final f = step / steps;
      final pt = LatLng(from.lat + (to.lat - from.lat) * f,
          from.lng + (to.lng - from.lng) * f);
      final r = (fromRot + dRot * f) % 360;
      _meShown = pt;
      _meRot = r;
      if (_car3dReady) _updateCar3D(pt, r);
      final me = _me;
      if (me != null) {
        me.geometry = Point(coordinates: Position(pt.lng, pt.lat));
        me.iconRotate = r;
        layer.update(me).catchError((Object _) {});
      }
      if (step >= steps) t.cancel();
    });
  }

  // ---- 3D car (Mapbox model layer with Taiz's own low-poly car) ----
  static const _carModel = 'asset://assets/models/taiz_car.glb';
  static const _carSource = 'taiz-car-src';
  static const _carLayer = 'taiz-car-3d';
  bool _car3dReady = false;

  // About the same size on screen at any zoom (shared by both 3D cars).
  // The car's size is worked out from the current zoom (Mapbox ignores
  // zoom formulas for 3D models), so it stays ~26 px long on screen.
  double _camZoom = 15;
  double _carScaleZoom = -1;
  double get _carScale {
    final lat = (_here?.lat ?? AppConfig.defaultLat) * math.pi / 180;
    final metersPerPx =
        40075016.686 * math.cos(lat) / (512 * math.pow(2, _camZoom));
    return (26 * AppSettings.carSize * metersPerPx / 4.5)
        .clamp(0.05, 1000.0)
        .toDouble();
  }

  double _mapBearing = 0; // for the compass
  bool _northUp = false;

  void _onCameraChanged(CameraChangedEventData e) {
    _camZoom = e.cameraState.zoom;
    final b = e.cameraState.bearing;
    if (_mode == _Mode.navigating &&
        ((b - _mapBearing + 540) % 360 - 180).abs() > 3 &&
        mounted) {
      setState(() => _mapBearing = b);
    }
    if ((_camZoom - _carScaleZoom).abs() < 0.15) return;
    _applyCarScale();
  }

  /// Re-applies the 3D car size (zoom or the Car size setting changed).
  void _applyCarScale() {
    _carScaleZoom = _camZoom;
    if (AppSettings.vehicle != Vehicle.car) return;
    final k = _carScale;
    if (_car3dReady) {
      _map?.style
          .setStyleLayerProperty(_carLayer, 'model-scale', [k, k, k])
          .catchError((Object _) {});
    }
    if (_mode != _Mode.navigating) _enablePuck();
  }

  String _carGeoJson(LatLng p) => '{"type":"Feature","geometry":{"type":"Point",'
      '"coordinates":[${p.lng},${p.lat}]},"properties":{}}';

  Future<void> _ensureCar3D(LatLng at, double rot) async {
    final style = _map?.style;
    if (style == null || _car3dReady) return;
    try {
      if (!await style.styleSourceExists(_carSource)) {
        await style.addSource(
            GeoJsonSource(id: _carSource, data: _carGeoJson(at)));
      }
      if (await style.styleLayerExists(_carLayer)) {
        await style.removeStyleLayer(_carLayer);
      }
      await style.addLayer(ModelLayer(
        id: _carLayer,
        sourceId: _carSource,
        // Local Flutter assets must be referenced directly by their URI.
        modelId: _carModel,
        modelType: ModelType.COMMON_3D,
        modelRotation: [0, 0, rot], // model faces north; rotate to the road
        // About the same size on screen at any zoom.
        modelScale: [_carScale, _carScale, _carScale],
        modelScaleMode: ModelScaleMode.MAP,
        modelCastShadows: true,
        modelEmissiveStrength: 0.6,
      ));
      _car3dReady = true;
    } catch (e) {
      debugPrint('3D car: $e'); // falls back to the flat car icon
    }
  }

  /// Switches arrow <-> 3D car during a trip immediately.
  Future<void> _applyVehicleInNav() async {
    final me = _me;
    final at = _meShown ?? _drivePoint ?? _here;
    if (AppSettings.vehicle == Vehicle.car) {
      if (at != null) await _ensureCar3D(at, _meRot);
      if (me != null) {
        me.image = await MarkerIcons.car();
        me.iconOpacity = _car3dReady ? 0 : 1; // flat car only as a fallback
        await _meLayer?.update(me);
      }
    } else {
      await _removeCar3D();
      if (me != null) {
        me.image = await MarkerIcons.navArrow();
        me.iconOpacity = 1;
        await _meLayer?.update(me);
      }
    }
  }

  void _updateCar3D(LatLng p, double rot) {
    final style = _map?.style;
    if (style == null) return;
    style
        .setStyleSourceProperty(_carSource, 'data', _carGeoJson(p))
        .catchError((Object _) {});
    style
        .setStyleLayerProperty(_carLayer, 'model-rotation', [0, 0, rot])
        .catchError((Object _) {});
  }

  Future<void> _removeCar3D() async {
    final style = _map?.style;
    _car3dReady = false;
    if (style == null) return;
    try {
      if (await style.styleLayerExists(_carLayer)) {
        await style.removeStyleLayer(_carLayer);
      }
    } catch (_) {}
  }

  Future<void> _hideArrow() async {
    _meAnim?.cancel();
    await _removeCar3D();
    _me = null;
    _meShown = null;
    _drivePoint = null;
    await _meLayer?.deleteAll();
  }

  Future<void> _setPuckVisible(bool visible) async {
    if (visible) {
      await _enablePuck();
    } else {
      await _map?.location
          .updateSettings(LocationComponentSettings(enabled: false));
    }
  }

  /// Mirrors the trip on Android Auto.
  void _sendToCar() {
    final p = _pos;
    if (p == null) return;
    final engine = _engine;
    final prog = _progress;
    if (_mode != _Mode.navigating || engine == null || prog == null) {
      CarBridge.update(active: false, lat: p.latitude, lng: p.longitude);
      return;
    }
    final steps = engine.route.steps;
    final step = steps.isEmpty
        ? null
        : steps[prog.stepIndex.clamp(0, steps.length - 1).toInt()];
    CarBridge.update(
      active: true,
      lat: prog.snapped.lat,
      lng: prog.snapped.lng,
      bearing: _camBearing,
      instruction: prog.banner?.text ?? step?.instruction ?? '',
      distanceToTurn: prog.distanceToManeuver,
      maneuverType: prog.banner?.type ?? step?.maneuverType ?? '',
      modifier: prog.banner?.modifier ?? step?.maneuverModifier ?? '',
      distanceLeft: prog.distanceRemaining,
      secondsLeft: prog.durationRemaining,
    );
  }

  // ---------------------------------------------------------------------------
  // Map setup

  Future<void> _onMapCreated(MapboxMap map) async {
    _map = map;
    await map.scaleBar.updateSettings(ScaleBarSettings(enabled: false));
    await map.compass.updateSettings(CompassSettings(enabled: false));
    _routeLayer = await map.annotations.createPolylineAnnotationManager();
    _routeLayerB = await map.annotations.createPolylineAnnotationManager();
    // Full brightness: the 3D map's light (dusk/night) must not darken
    // the route colour the driver picked.
    for (final l in [_routeLayer!, _routeLayerB!]) {
      await l.setLineEmissiveStrength(1.0);
    }
    // Turn arrow at the next junction, drawn above the route.
    _turnLine = await map.annotations.createPolylineAnnotationManager();
    await _turnLine!.setLineEmissiveStrength(1.0);
    _turnHead = await map.annotations.createPointAnnotationManager();
    await _turnHead!.setIconRotationAlignment(IconRotationAlignment.MAP);
    await _turnHead!.setIconPitchAlignment(IconPitchAlignment.MAP);
    await _turnHead!.setIconAllowOverlap(true);
    await _turnHead!.setIconEmissiveStrength(1.0);
    _destLayer = await map.annotations.createPointAnnotationManager();
    _reportLayer = await map.annotations.createPointAnnotationManager();
    _meLayer = await map.annotations.createPointAnnotationManager();
    await _meLayer!.setIconRotationAlignment(IconRotationAlignment.MAP);
    await _meLayer!.setIconPitchAlignment(IconPitchAlignment.MAP);
    await _meLayer!.setIconAllowOverlap(true);
    await _meLayer!.setIconEmissiveStrength(1.0);
    await _destLayer!.setIconEmissiveStrength(1.0);
    await _reportLayer!.setIconEmissiveStrength(1.0);
    // Tap a place or area name on the map to drive there.
    map.addInteraction(TapInteraction(StandardPOIs(), (feature, ctx) {
      _onPlaceTapped(feature.name, feature.geometry, ctx);
    }));
    map.addInteraction(TapInteraction(StandardPlaceLabels(), (feature, ctx) {
      _onPlaceTapped(feature.name, feature.geometry, ctx);
    }));
    _reportLayer!.tapEvents(onTap: (a) {
      final r = _annotationReports[a.id];
      if (r != null) _openReport(r);
    });
    await _enablePuck();
    _drawReports();
  }

  void _onStyleLoaded(StyleLoadedEventData _) => _applyMapStyle();

  Future<void> _onPlaceTapped(String? name, Map<String?, Object?> geometry,
      MapContentGestureContext ctx) async {
    if (_mode == _Mode.navigating || !mounted) return;
    var at = LatLng(ctx.point.coordinates.lat.toDouble(),
        ctx.point.coordinates.lng.toDouble());
    final coords = geometry['coordinates'];
    if (geometry['type'] == 'Point' && coords is List && coords.length >= 2) {
      at = LatLng((coords[1] as num).toDouble(), (coords[0] as num).toDouble());
    }
    final title = (name == null || name.isEmpty) ? tr('موقع', 'Place') : name;
    final go = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w800)),
              if (_here != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(formatDistance(haversine(_here!, at)),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey[700])),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: kBrand,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () => Navigator.of(context).pop(true),
                icon: const Icon(Icons.directions_car),
                label: Text(tr('القيادة إلى هنا', 'Drive here'),
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ),
    );
    if (go == true) await _previewRoutesTo(Place(title, '', at));
  }

  /// Light preset, 3D buildings and labels from Settings (Mapbox Standard).
  Future<void> _applyMapStyle() async {
    final style = _map?.style;
    if (style == null) return;
    final nav = _mode == _Mode.navigating;
    final preset =
        nav ? AppSettings.tripLook : AppSettings.lightPreset(DateTime.now());
    final config = <String, Object>{
      'lightPreset': preset,
      'show3dObjects': AppSettings.buildings3d,
      // Our own taller buildings replace Standard's (landmarks/trees stay).
      'show3dBuildings': false,
      // Waddini draws its own places (see _applyPlacesLayer).
      'showPointOfInterestLabels': false,
      'showTransitLabels': !nav, // cleaner view while driving
    };
    for (final e in config.entries) {
      try {
        await style.setStyleImportConfigProperty('basemap', e.key, e.value);
      } catch (err) {
        debugPrint('style ${e.key}: $err');
      }
    }
    await _applyBuildings(style, preset);
    await _applyTraffic(style);
    await _applyPlacesLayer(style);
  }

  static const _placesSrc = 'waddini-places-src';
  static const _placesLayer = 'waddini-places';
  Timer? _placesTimer;

  /// Waddini's own places on the map: category icon and name.
  Future<void> _applyPlacesLayer(StyleManager style) async {
    try {
      if (!await style.styleSourceExists(_placesSrc)) {
        await style.addSource(GeoJsonSource(
            id: _placesSrc, data: '{"type":"FeatureCollection","features":[]}'));
      }
      if (!await style.styleLayerExists(_placesLayer)) {
        await style.addLayer(SymbolLayer(
          id: _placesLayer,
          sourceId: _placesSrc,
          slot: 'top',
          minZoom: 14,
          textFieldExpression: [
            'format',
            ['get', 'e'], {'font-scale': 1.35},
            '\n', {},
            ['get', 'n'], {'font-scale': 0.82},
          ],
          textSize: 13,
          textMaxWidth: 8,
          textLineHeight: 1.15,
          textAnchor: TextAnchor.TOP,
          textPadding: 3,
          symbolSortKeyExpression: ['-', 100, ['get', 'r']],
          textColor: 0xFFF2F6FA,
          textHaloColor: 0xEB0A121E,
          textHaloWidth: 1.6,
          textEmissiveStrength: 1,
        ));
      }
      await style.setStyleLayerProperty(
          _placesLayer, 'visibility', AppSettings.poiLabels ? 'visible' : 'none');
    } catch (e) {
      debugPrint('places layer: $e');
    }
    _refreshPlaces();
  }

  /// Fills the places layer with what is around the map centre.
  void _refreshPlaces() {
    _placesTimer?.cancel();
    _placesTimer = Timer(const Duration(milliseconds: 250), () async {
      final map = _map;
      if (map == null || !mounted) return;
      try {
        final cam = await map.getCameraState();
        final z = cam.zoom;
        List<LocalPlace> hits = const [];
        if (z >= 14 && _mode != _Mode.navigating && AppSettings.poiLabels) {
          final c = cam.center.coordinates;
          final lat = c.lat.toDouble(), lng = c.lng.toDouble();
          // Roughly the visible area (wider when the map is tilted).
          final km = 40075 / math.pow(2, z) * (cam.pitch > 30 ? 3.0 : 2.0);
          final dLat = km / 111.0;
          final dLng = km / (111.0 * math.cos(lat * math.pi / 180));
          hits = LocalPlaces.inBox(lat - dLat, lng - dLng, lat + dLat, lng + dLng);
        }
        final features = [
          for (final p in hits)
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [p.location.lng, p.location.lat],
              },
              'properties': {
                'n': p.displayName,
                'e': categoryById(p.category)?.emoji ?? '📍',
                'r': p.rank,
              },
            },
        ];
        await map.style.setStyleSourceProperty(_placesSrc, 'data',
            jsonEncode({'type': 'FeatureCollection', 'features': features}));
      } catch (e) {
        debugPrint('places refresh: $e');
      }
    });
  }

  /// A long press on one of Waddini's places on the map.
  Future<Place?> _placeAt(ScreenCoordinate p) async {
    final map = _map;
    if (map == null) return null;
    try {
      final hits = await map.queryRenderedFeatures(
        RenderedQueryGeometry.fromScreenBox(ScreenBox(
            min: ScreenCoordinate(x: p.x - 16, y: p.y - 16),
            max: ScreenCoordinate(x: p.x + 16, y: p.y + 16))),
        RenderedQueryOptions(layerIds: [_placesLayer]),
      );
      for (final h in hits) {
        final f = h?.queriedFeature.feature;
        if (f == null) continue;
        final props = (f['properties'] as Map?) ?? const {};
        final coords = ((f['geometry'] as Map?)?['coordinates'] as List?) ?? const [];
        if (coords.length < 2) continue;
        return Place('${props['n'] ?? tr('مكان', 'Place')}', '',
            LatLng((coords[1] as num).toDouble(), (coords[0] as num).toDouble()));
      }
    } catch (e) {
      debugPrint('placeAt: $e');
    }
    return null;
  }

  /// 3D buildings from Mapbox Streets, with heights scaled up for a more
  /// realistic city feel while driving (Settings → Building height).
  /// Buildings Mapbox doesn't have yet (Overture Maps: OSM + Microsoft +
  /// Google Open Buildings), bundled at build time.
  Future<void> _applyExtraBuildings(
      StyleManager style, double k, bool dark) async {
    const srcId = 'waddini-extra-buildings-src';
    const layerId = 'waddini-extra-buildings-3d';
    try {
      if (await style.styleLayerExists(layerId)) {
        await style.removeStyleLayer(layerId);
      }
      if (!await style.styleSourceExists(srcId)) {
        final data =
            await rootBundle.loadString('assets/buildings/extra.geojson');
        if (!data.contains('Polygon')) return;
        await style.addSource(GeoJsonSource(id: srcId, data: data));
      }
      await style.addLayer(FillExtrusionLayer(
        id: layerId,
        sourceId: srcId,
        minZoom: 14.5,
        slot: 'middle',
        fillExtrusionHeightExpression: [
          '*',
          ['max', ['coalesce', ['get', 'height'], 0], 9],
          k,
        ],
        fillExtrusionColor: dark ? 0xFF6B7489 : 0xFFE4DED4,
        fillExtrusionEmissiveStrength: dark ? 0.12 : 0.0,
        fillExtrusionOpacity: 0.96,
        fillExtrusionAmbientOcclusionIntensity: 0.4,
      ));
    } catch (e) {
      debugPrint('extra buildings: $e');
    }
  }

  /// Live traffic (Mapbox Traffic v1) coloured on every road.
  Future<void> _applyTraffic(StyleManager style) async {
    const srcId = 'waddini-traffic-src';
    const layerId = 'waddini-traffic';
    try {
      if (await style.styleLayerExists(layerId)) {
        await style.removeStyleLayer(layerId);
      }
      if (!AppSettings.traffic) return;
      if (!await style.styleSourceExists(srcId)) {
        await style.addSource(VectorSource(
            id: srcId, url: 'mapbox://mapbox.mapbox-traffic-v1'));
      }
      await style.addLayer(LineLayer(
        id: layerId,
        sourceId: srcId,
        sourceLayer: 'traffic',
        minZoom: 9,
        slot: 'middle',
        lineCap: LineCap.ROUND,
        lineJoin: LineJoin.ROUND,
        lineColorExpression: [
          'match',
          ['get', 'congestion'],
          'low', '#2ECC71',
          'moderate', '#F5B800',
          'heavy', '#FF4D4D',
          'severe', '#B0123B',
          '#2ECC71',
        ],
        // Two-way roads: each direction on its own side.
        lineOffsetExpression: [
          'interpolate', ['linear'], ['zoom'],
          12, 0.8,
          18, 4.0,
        ],
        lineWidthExpression: [
          'interpolate', ['linear'], ['zoom'],
          10, 1.2,
          14, 2.5,
          18, 6.0,
        ],
        lineOpacity: 0.85,
        lineEmissiveStrength: 1.0,
      ));
    } catch (e) {
      debugPrint('traffic: $e');
    }
  }

  Future<void> _applyBuildings(StyleManager style, String preset) async {
    const srcId = 'taiz-buildings-src';
    const layerId = 'taiz-buildings-3d';
    try {
      if (await style.styleLayerExists(layerId)) {
        await style.removeStyleLayer(layerId);
      }
      if (!AppSettings.buildings3d) return;
      if (!await style.styleSourceExists(srcId)) {
        await style.addSource(VectorSource(
            id: srcId, url: 'mapbox://mapbox.mapbox-streets-v8'));
      }
      final k = AppSettings.buildingScale;
      final dark = preset == 'night' || preset == 'dusk';
      await style.addLayer(FillExtrusionLayer(
        id: layerId,
        sourceId: srcId,
        sourceLayer: 'building',
        minZoom: 14.5,
        slot: 'middle',
        filter: ['==', ['get', 'extrude'], 'true'],
        // Buildings without height data get 3 floors (9 m), then scaled.
        fillExtrusionHeightExpression: [
          '*',
          ['max', ['coalesce', ['get', 'height'], 0], 9],
          k,
        ],
        fillExtrusionBaseExpression: [
          '*',
          ['coalesce', ['get', 'min_height'], 0],
          k,
        ],
        fillExtrusionColor: dark ? 0xFF6B7489 : 0xFFE4DED4,
        fillExtrusionEmissiveStrength: dark ? 0.12 : 0.0,
        fillExtrusionOpacity: 0.96,
        fillExtrusionAmbientOcclusionIntensity: 0.4,
      ));
      await _applyExtraBuildings(style, k, dark);
    } catch (e) {
      debugPrint('buildings: $e');
    }
  }

  Vehicle _shownVehicle = AppSettings.vehicle;

  double _shownCarSize = AppSettings.carSize;

  void _onSettingsChanged() {
    if (_shownCarSize != AppSettings.carSize) {
      _shownCarSize = AppSettings.carSize;
      _applyCarScale();
    }
    if (_shownVehicle != AppSettings.vehicle) {
      _shownVehicle = AppSettings.vehicle;
      if (_mode == _Mode.navigating) {
        _applyVehicleInNav(); // swap right away, no waiting for GPS
      } else {
        _enablePuck();
      }
    }
    if (_routes.isNotEmpty) _drawRoutes(trimFrom: _lastTrimAlong < 0 ? 0 : _lastTrimAlong);
    _voice.muted = !AppSettings.voice;
    _voice.init(); // language may have changed
    _applyMapStyle();
    if (_mode == _Mode.navigating) _followCamera(force: true);
    if (mounted) setState(() {});
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
  }

  void _onScroll(MapContentGestureContext _) {
    if (_following) setState(() => _following = false);
  }

  Future<void> _onLongTap(MapContentGestureContext ctx) async {
    if (_mode == _Mode.navigating) return;
    final named = await _placeAt(ctx.touchPosition);
    if (named != null) {
      await _previewRoutesTo(named);
      return;
    }
    final c = ctx.point.coordinates;
    final at = LatLng(c.lat.toDouble(), c.lng.toDouble());
    final place = await _search.reverse(at) ??
        Place(tr('موقع محدد', 'Dropped pin'), '${at.lat.toStringAsFixed(5)}, ${at.lng.toStringAsFixed(5)}', at);
    await _previewRoutesTo(place);
  }

  // ---------------------------------------------------------------------------
  // Drawing

  Future<void> _routeDrawQueue = Future<void>.value();

  /// Redraws the route lines. Calls are queued so they never interleave.
  Future<void> _drawRoutes({double trimFrom = 0, LatLng? trimPoint}) {
    _routeDrawQueue = _routeDrawQueue
        .then((_) => _drawRoutesNow(trimFrom, trimPoint))
        .catchError((Object e) => debugPrint('drawRoutes: $e'));
    return _routeDrawQueue;
  }

  Future<void> _drawRoutesNow(double trimFrom, LatLng? trimPoint) async {
    // Draw into the hidden buffer, then clear the visible one and swap,
    // so the line never blinks while it is being trimmed.
    final layer = _routeOnA ? _routeLayerB : _routeLayer;
    final old = _routeOnA ? _routeLayer : _routeLayerB;
    if (layer == null || old == null) return;
    if (_routes.isEmpty) {
      await layer.deleteAll();
      await old.deleteAll();
      return;
    }

    final options = <PolylineAnnotationOptions>[];

    // Alternatives (only while previewing), drawn grey underneath.
    if (_mode == _Mode.preview) {
      for (var i = 0; i < _routes.length; i++) {
        if (i == _selected) continue;
        options.add(PolylineAnnotationOptions(
          geometry: _lineString(_routes[i].coordinates),
          lineColor: 0xFFA9B4C2,
          lineWidth: 7,
          lineBorderColor: 0xFF7D8896,
          lineBorderWidth: 1.5,
          lineJoin: LineJoin.ROUND,
        ));
      }
    }

    // Selected route, split into traffic-coloured chunks.
    final r = _routes[_selected];
    final coords = r.coordinates;
    var startSeg = 0;
    if (trimFrom > 0) {
      while (startSeg < coords.length - 2 &&
          r.cumulative[startSeg + 1] < trimFrom) {
        startSeg++;
      }
    }
    final start = trimPoint ?? coords[startSeg];
    final remaining = <LatLng>[start, ...coords.skip(startSeg + 1)];

    // Whole route in the colour the driver picked, with a neon glow…
    if (remaining.length > 1) {
      options.add(PolylineAnnotationOptions(
        geometry: _lineString(remaining),
        lineColor: AppSettings.routeColor,
        lineWidth: 30,
        lineBlur: 18,
        lineOpacity: 0.55,
        lineJoin: LineJoin.ROUND,
      ));
      options.add(PolylineAnnotationOptions(
        geometry: _lineString(remaining),
        lineColor: AppSettings.routeColor,
        lineWidth: 10,
        lineBorderColor: _darker(AppSettings.routeColor),
        lineBorderWidth: 1.2,
        lineJoin: LineJoin.ROUND,
      ));
      // bright core
      options.add(PolylineAnnotationOptions(
        geometry: _lineString(remaining),
        lineColor: _lighter(AppSettings.routeColor),
        lineWidth: 3,
        lineOpacity: 0.85,
        lineJoin: LineJoin.ROUND,
      ));
    }
    // …with only real traffic jams drawn on top as a thinner line.
    var chunk = <LatLng>[start];
    Congestion? current;
    for (var i = startSeg; i < coords.length - 1; i++) {
      final c = i < r.congestion.length ? r.congestion[i] : Congestion.unknown;
      final jam = c == Congestion.heavy || c == Congestion.severe ? c : null;
      if (jam != current) {
        if (current != null && chunk.length > 1) {
          options.add(_jamChunk(chunk, current));
        }
        chunk = <LatLng>[i == startSeg ? start : coords[i]];
      }
      current = jam;
      chunk.add(coords[i + 1]);
    }
    if (current != null && chunk.length > 1) {
      options.add(_jamChunk(chunk, current));
    }

    await layer.createMulti(options);
    await old.deleteAll();
    _routeOnA = !_routeOnA;

    // Android Auto / CarPlay get the remaining route too.
    if (_mode == _Mode.navigating && trimPoint != null) {
      CarBridge.route(remaining);
    }
  }

  PolylineAnnotationOptions _jamChunk(List<LatLng> pts, Congestion c) =>
      PolylineAnnotationOptions(
        geometry: _lineString(pts),
        lineColor: c == Congestion.severe ? 0xFFB00020 : 0xFFE53935,
        lineWidth: 5,
        lineJoin: LineJoin.ROUND,
      );

  static int _lighter(int argb) {
    final c = Color(argb);
    int mix(double v) => (v * 255 + (255 - v * 255) * 0.55).round();
    return Color.fromARGB(255, mix(c.r), mix(c.g), mix(c.b)).toARGB32();
  }

  final ValueNotifier<ArInfo> _arInfo = ValueNotifier(const ArInfo());

  // ---- Merges / lane changes from map data
  List<_LaneEvent> _laneEvents = const [];
  Object? _laneEventsRoute;
  final Set<int> _laneSpoken = {};
  _LaneEvent? _laneNow;
  double _laneNowDist = 0;

  void _buildLaneEvents() {
    final engine = _engine;
    if (engine == null || identical(_laneEventsRoute, engine.route)) return;
    _laneEventsRoute = engine.route;
    _laneSpoken.clear();
    final ev = <_LaneEvent>[];
    final steps = engine.route.steps;
    final cum = engine.route.cumulative;
    double stepAlong(NavStep s) =>
        s.startIndex < cum.length ? cum[s.startIndex] : 0;
    // Merges and ramps from the maneuvers.
    for (final s in steps) {
      final side = (s.maneuverModifier ?? '').contains('left')
          ? 'left'
          : (s.maneuverModifier ?? '').contains('right')
              ? 'right'
              : '';
      if (s.maneuverType == 'merge') {
        ev.add(_LaneEvent(stepAlong(s), 'merge', side));
      } else if (s.maneuverType == 'on ramp') {
        ev.add(_LaneEvent(stepAlong(s), 'onramp', side));
      }
    }
    // Lane count dropping between known points = a lane ends.
    (double, int)? prev;
    for (final s in steps) {
      for (final (p, n) in s.laneSites) {
        final a = engine.distanceAheadTo(p, 0, corridor: 30);
        if (a == null) continue;
        if (prev != null && n < prev.$2 && a - prev.$1 < 1500) {
          ev.add(_LaneEvent(a, 'laneEnds', ''));
        }
        prev = (a, n);
      }
    }
    ev.sort((x, y) => x.along.compareTo(y.along));
    _laneEvents = ev;
  }

  String _laneText(_LaneEvent e) {
    switch (e.kind) {
      case 'merge':
        return e.side == 'left'
            ? tr('اندماج مسارات من اليسار', 'Lanes merge from the left')
            : e.side == 'right'
                ? tr('اندماج مسارات من اليمين', 'Lanes merge from the right')
                : tr('اندماج مسارات', 'Lanes merge');
      case 'onramp':
        return tr('اندماج مع طريق سريع', 'Merging onto the highway');
      default:
        return tr('مسار ينتهي، الطريق يضيق', 'Lane ends, road narrows');
    }
  }

  void _checkLaneEvents(NavProgress prog) {
    _buildLaneEvents();
    _laneNow = null;
    for (var i = 0; i < _laneEvents.length; i++) {
      final d = _laneEvents[i].along - prog.distanceAlong;
      if (d < -20) continue;
      if (d > 400) break;
      _laneNow = _laneEvents[i];
      _laneNowDist = math.max(0, d);
      if (d < 300 && !_laneSpoken.contains(i)) {
        _laneSpoken.add(i);
        _voice.speak(tr('انتبه، ', 'Caution, ') + _laneText(_laneEvents[i]));
      }
      break;
    }
  }

  void _updateAr(geo.Position p, NavProgress? prog) {
    if (prog == null) return;
    final steps = _engine?.route.steps ?? const <NavStep>[];
    final i = prog.stepIndex;
    final next = i + 1 < steps.length ? steps[i + 1] : null;
    final cur = i < steps.length ? steps[i] : null;
    final engine = _engine!;
    final o = prog.snapped;
    final kx = 111320 * math.cos(o.lat * math.pi / 180);
    const ky = 110540.0;
    final total = engine.route.cumulative.last;
    final es = <double>[], ns = <double>[], al = <double>[];
    for (var a = math.max(0.0, prog.distanceAlong - 10);
        a <= math.min(total, prog.distanceAlong + 320);
        a += 3) {
      final pt = engine.pointAlong(a).$1;
      es.add((pt.lng - o.lng) * kx);
      ns.add((pt.lat - o.lat) * ky);
      al.add(a);
    }
    _arInfo.value = ArInfo(
      routeE: es,
      routeN: ns,
      routeAlong: al,
      alongAtFix: prog.distanceAlong,
      maneuverAlong: prog.distanceAlong + prog.distanceToManeuver,
      laneAlert: _laneNow == null ? '' : _laneText(_laneNow!),
      lanes: (prog.banner?.lanes.isNotEmpty ?? false)
          ? prog.banner!.lanes
          : (next?.approachLanes ?? const <LaneInfo>[]),
      laneAlertDistance: _laneNowDist,
      speedMs: math.max(0, p.speed),
      fixTime: DateTime.now(),
      speedKmh: math.max(0, p.speed * 3.6),
      limitKmh: prog.speedLimitKmh,
      tolerance: AppSettings.speedWarning ? AppSettings.speedTolerance : 999,
      distanceToManeuver: prog.distanceToManeuver,
      instruction: prog.banner?.text ?? next?.instruction ?? cur?.instruction ?? '',
      street: next?.name ?? '',
      type: prog.banner?.type ?? next?.maneuverType,
      modifier: prog.banner?.modifier ?? next?.maneuverModifier,
      distanceLeft: prog.distanceRemaining,
      durationLeft: prog.durationRemaining,
    );
  }

  Future<void> _openAr() async {
    final back3d = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ArScreen(info: _arInfo, onSpeak: _voice.speak),
    ));
    if (back3d == true && mounted) {
      // Return to the tilted 3D trip view, following the car.
      setState(() {
        AppSettings.tripFlat = false;
        _following = true;
      });
      AppSettings.save();
      _followNow();
    }
  }

  PolylineAnnotationManager? _turnLine;
  PointAnnotationManager? _turnHead;
  int _arrowStep = -1;

  /// True when the next maneuver is a real choice of road (turn, fork,
  /// ramp/bridge, exit, roundabout), not "continue straight".
  bool _isDecision(NavProgress prog) {
    final steps = _engine?.route.steps ?? const <NavStep>[];
    final next = prog.stepIndex + 1 < steps.length ? steps[prog.stepIndex + 1] : null;
    final type = prog.banner?.type ?? next?.maneuverType;
    final mod = prog.banner?.modifier ?? next?.maneuverModifier;
    if (type == null || type == 'arrive' || type == 'depart') return false;
    if ((type == 'continue' || type == 'new name') &&
        (mod == null || mod == 'straight')) {
      return false;
    }
    return true;
  }

  /// White arrow on the road showing exactly which way to go at the junction.
  Future<void> _updateTurnArrow(NavProgress? prog) async {
    final eng = _engine;
    final line = _turnLine, head = _turnHead;
    if (line == null || head == null) return;
    final show = eng != null &&
        prog != null &&
        !prog.arrived &&
        prog.distanceToManeuver < 450 &&
        _isDecision(prog);
    final key = show ? prog!.stepIndex : -1;
    if (key == _arrowStep) return;
    _arrowStep = key;
    try {
      await line.deleteAll();
      await head.deleteAll();
      if (!show) return;
      final engine = _engine!;
      final total = engine.route.cumulative.last;
      final m = prog!.distanceAlong + prog.distanceToManeuver;
      final from = math.max(0.0, m - 35);
      final to = math.min(total, m + 30);
      final pts = <LatLng>[];
      for (var a = from; a < to; a += 2.5) {
        pts.add(engine.pointAlong(a).$1);
      }
      final (tip, brg) = engine.pointAlong(to);
      pts.add(tip);
      if (pts.length < 2) return;
      await line.createMulti([
        PolylineAnnotationOptions(
            geometry: _lineString(pts),
            lineColor: 0xFF0E1424,
            lineWidth: 15,
            lineJoin: LineJoin.ROUND),
        PolylineAnnotationOptions(
            geometry: _lineString(pts),
            lineColor: 0xFFFFFFFF,
            lineWidth: 9,
            lineJoin: LineJoin.ROUND),
      ]);
      await head.create(PointAnnotationOptions(
        geometry: Point(coordinates: Position(tip.lng, tip.lat)),
        image: await MarkerIcons.turnHead(),
        iconSize: 0.5,
        iconRotate: brg,
      ));
    } catch (e) {
      debugPrint('turn arrow: $e');
    }
  }

  void _followNow() {
    if (_mode == _Mode.navigating) _followCamera(force: true);
  }

  /// Trip map lighting: night → dusk → day.
  void _cycleTripLook() {
    const order = ['night', 'dusk', 'day'];
    final i = order.indexOf(AppSettings.tripLook);
    AppSettings.tripLook = order[(i + 1) % order.length];
    AppSettings.save();
    _applyMapStyle();
    _toast({
      'night': tr('ليلي', 'Night'),
      'dusk': tr('غروب', 'Dusk'),
      'day': tr('نهاري', 'Day'),
    }[AppSettings.tripLook]!);
    setState(() {});
  }

  static int _darker(int argb) {
    final c = Color(argb);
    return Color.fromARGB(255, (c.r * 255 * 0.8).round(),
            (c.g * 255 * 0.8).round(), (c.b * 255 * 0.8).round())
        .toARGB32();
  }

  LineString _lineString(List<LatLng> pts) =>
      LineString(coordinates: [for (final p in pts) Position(p.lng, p.lat)]);

  Future<void> _drawDestination() async {
    final layer = _destLayer;
    if (layer == null) return;
    await layer.deleteAll();
    final d = _destination;
    if (d == null) return;
    await layer.create(PointAnnotationOptions(
      geometry: Point(coordinates: Position(d.location.lng, d.location.lat)),
      image: await MarkerIcons.destination(),
      iconSize: 0.8,
      iconAnchor: IconAnchor.BOTTOM,
      textField: tr('وجهتك', 'Your destination'),
      textAnchor: TextAnchor.LEFT,
      textOffset: [1.6, -2.6],
      textSize: 15,
      textColor: 0xFFFFFFFF,
      textHaloColor: 0xE60E1424,
      textHaloWidth: 6,
      textEmissiveStrength: 1,
      iconEmissiveStrength: 1,
    ));
  }

  bool _drawingReports = false;
  bool _reportsDirty = false;

  Future<void> _drawReports() async {
    final layer = _reportLayer;
    if (layer == null) return;
    if (_drawingReports) {
      _reportsDirty = true;
      return;
    }
    _drawingReports = true;
    try {
      do {
        _reportsDirty = false;
        final list = _reports.reports;
        final options = <PointAnnotationOptions>[];
        for (final r in list) {
          options.add(PointAnnotationOptions(
            geometry: Point(
                coordinates: Position(r.location.lng, r.location.lat)),
            image: await MarkerIcons.emojiPin(r.type.emoji, r.type.color),
            iconSize: 0.6,
          ));
        }
        await layer.deleteAll();
        _annotationReports.clear();
        if (options.isEmpty) continue;
        final created = await layer.createMulti(options);
        for (var i = 0; i < created.length && i < list.length; i++) {
          final a = created[i];
          if (a != null) _annotationReports[a.id] = list[i];
        }
      } while (_reportsDirty);
    } finally {
      _drawingReports = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Search & route preview

  Future<void> _openSearch([String? category]) async {
    final place = await Navigator.of(context).push<Place>(MaterialPageRoute(
      builder: (_) => SearchPage(
          search: _search, near: _here, recent: _recent, initialCategory: category),
    ));
    if (place != null) await _previewRoutesTo(place);
  }

  Future<void> _previewRoutesTo(Place place) async {
    final here = _here;
    if (here == null) {
      _toast(tr('بانتظار إشارة GPS…', 'Waiting for GPS…'));
      return;
    }
    _recent.removeWhere((p) => p.name == place.name);
    _recent.insert(0, place);
    if (_recent.length > 8) _recent.removeLast();

    setState(() {
      _destination = place;
      _loadingRoute = true;
      _mode = _Mode.preview;
    });
    await _drawDestination();
    try {
      final routes = await _directions.route(
        origin: here,
        destination: place.location,
        headingDegrees: _heading,
      );
      if (!mounted) return;
      setState(() {
        _routes = routes;
        _selected = 0;
        _loadingRoute = false;
      });
      await _drawRoutes();
      _showOverview();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingRoute = false);
      _toast(tr('تعذّر إيجاد طريق', 'Could not find a route'));
      debugPrint('route: $e');
    }
  }

  void _showOverview() {
    if (_routes.isEmpty) return;
    setStateWithViewportAnimation(() {
      _following = false;
      _viewport = OverviewViewportState(
        geometry: _lineString(_routes[_selected].coordinates),
        geometryPadding: const EdgeInsets.fromLTRB(50, 140, 50, 340),
      );
    });
  }

  void _selectRoute(int i) {
    setState(() => _selected = i);
    _drawRoutes();
  }

  void _cancelPreview() {
    setState(() {
      _mode = _Mode.browse;
      _routes = [];
      _destination = null;
    });
    _drawRoutes();
    _drawDestination();
    _recenter();
  }

  // ---------------------------------------------------------------------------
  // Navigation

  void _startNavigation() {
    if (_routes.isEmpty) return;
    final route = _routes[_selected];
    _routes = [route];
    _selected = 0;
    _engine = NavigationEngine(route, onSpeak: _voice.speak);
    CarBridge.route(route.coordinates);
    _alerted.clear();
    _alertReport = null;
    _lastTrimAlong = -1e9;
    WakelockPlus.enable();
    _listenLocation(background: true);
    _setPuckVisible(false); // the snapped arrow replaces the GPS dot
    setState(() => _mode = _Mode.navigating);
    _applyMapStyle();
    _drawRoutes();
    _recenter();
    // The first GPS fix makes the engine speak the opening instruction.
    final here = _here;
    if (here != null) _progress = _engine!.update(here);
    _fasterRouteTimer?.cancel();
    _fasterRouteTimer = Timer.periodic(
        AppConfig.fasterRouteCheck, (_) => _reroute(reason: 'faster'));
  }

  void _stopNavigation() {
    _fasterRouteTimer?.cancel();
    _engine = null;
    _progress = null;
    _updateTurnArrow(null);
    WakelockPlus.disable();
    _listenLocation(background: false);
    _hideArrow();
    _setPuckVisible(true);
    Future<void>.delayed(Duration.zero, _applyMapStyle);
    _voice.stop();
    CarBridge.stop();
    setState(() {
      _mode = _Mode.browse;
      _routes = [];
      _destination = null;
      _alertReport = null;
      _confirmReport = null;
    });
    _drawRoutes();
    _drawDestination();
    _recenter();
  }

  void _onArrived() {
    final name = _destination?.name ?? tr('وجهتك', 'your destination');
    _stopNavigation();
    _voice.speak(tr('لقد وصلت إلى $name', 'You have arrived at $name'));
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('لقد وصلت 🏁', 'You have arrived 🏁')),
        content: Text(name),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(tr('حسناً', 'OK'))),
        ],
      ),
    );
  }

  /// Off-route -> always reroute. 'faster' -> switch only if it saves time.
  Future<void> _reroute({required String reason}) async {
    final here = _here;
    final dest = _destination;
    final engine = _engine;
    if (here == null || dest == null || engine == null || _rerouting) return;
    final now = DateTime.now();
    if (reason == 'off' &&
        now.difference(_lastReroute) < const Duration(seconds: 3)) {
      return;
    }
    _lastReroute = now;
    _rerouting = true;
    if (reason == 'off') setState(() {});
    try {
      final routes = await _directions.route(
        origin: here,
        destination: dest.location,
        headingDegrees: _heading,
        alternatives: false,
      );
      if (routes.isEmpty || _engine == null) return;
      final best = routes.first;
      if (reason == 'faster') {
        final left = _progress?.durationRemaining ?? double.infinity;
        final saving = left - best.duration;
        if (saving < AppConfig.fasterRouteMinSavingSec) return;
        _voice.speak(
            tr('وجدت طريقاً أسرع، يوفّر ${(saving / 60).round()} دقيقة',
                'Found a faster route. Saving ${(saving / 60).round()} minutes.'));
        _toast(tr('طريق أسرع · يوفّر ${formatDuration(saving)}',
            'Faster route found · saves ${formatDuration(saving)}'));
      } else {
        // The wrong-road sound has already played; no extra speech.
      }
      engine.replaceRoute(best);
      CarBridge.route(best.coordinates);
      _routes = [best];
      _selected = 0;
      _lastTrimAlong = -1e9;
      await _drawRoutes();
    } catch (_) {
      // keep the old route; we'll retry on the next off-route fix
    } finally {
      _rerouting = false;
      if (mounted) setState(() {});
    }
  }

  void _checkReportsAhead(NavProgress prog) {
    final engine = _engine;
    if (engine == null) return;

    // Track the active alert until we pass it, then ask "still there?".
    final active = _alertReport;
    if (active != null) {
      final d = engine.distanceAheadTo(active.location, prog.distanceAlong);
      if (d == null) {
        _alertReport = null;
        if (active.type != ReportType.camera) _askStillThere(active);
      } else {
        _alertDistance = d;
      }
      return;
    }

    if (!AppSettings.reportAlerts) return;
    for (final r in _reports.reports) {
      if (_alerted.contains(r.id)) continue;
      if (haversine(prog.snapped, r.location) > AppConfig.reportAlertMeters) {
        continue;
      }
      final d = engine.distanceAheadTo(r.location, prog.distanceAlong);
      if (d != null && d <= AppConfig.reportAlertMeters) {
        _alerted.add(r.id);
        _alertReport = r;
        _alertDistance = d;
        _voice.speak(r.type.spokenAlert);
        break;
      }
    }
  }

  void _askStillThere(Report r) {
    _confirmTimer?.cancel();
    setState(() => _confirmReport = r);
    _confirmTimer = Timer(const Duration(seconds: 12), () {
      if (mounted) setState(() => _confirmReport = null);
    });
  }

  // ---------------------------------------------------------------------------
  // Reports

  Future<void> _addReport() async {
    final here = _here;
    if (here == null) {
      _toast(tr('بانتظار إشارة GPS…', 'Waiting for GPS…'));
      return;
    }
    final type = await showReportSheet(context);
    if (type == null) return;
    final r = await _reports.add(type, here);
    if (r == null) {
      _toast(tr('تعذّر إرسال البلاغ. تحقق من الاتصال.', 'Could not send report. Check your connection.'));
    } else {
      _alerted.add(r.id); // don't alert ourselves
      _toast(_reports.isShared
          ? tr('شكراً! تم إبلاغ السائقين: ${type.label}',
              'Thanks! ${type.label} reported to other drivers')
          : tr('تم الحفظ على هذا الهاتف فقط', 'Saved on this phone only'));
    }
  }

  Future<void> _openReport(Report r) async {
    final answer = await showReportDetails(context, r);
    if (answer != null) await _reports.vote(r, stillThere: answer);
  }

  // ---------------------------------------------------------------------------
  // Camera

  double _camBearing = 0;
  LatLng? _lastCamPoint;
  LatLng? _lastSnapped;

  /// Puts the camera back on the driver.
  void _recenter() {
    final pos = _pos;
    if (_mode == _Mode.navigating) {
      // Camera is driven manually on every GPS fix (see _followCamera).
      setState(() {
        _following = true;
        _viewport = const IdleViewportState();
      });
      _followCamera(force: true);
      return;
    }
    if (pos == null) return;
    setStateWithViewportAnimation(() {
      _following = true;
      // Opens in 3D: tilted view so buildings stand up right away.
      final threeD = AppSettings.buildings3d;
      _viewport = CameraViewportState(
        center: Point(coordinates: Position(pos.longitude, pos.latitude)),
        zoom: threeD ? 16.3 : 15,
        bearing: _browseHasBearing ? _browseBearing : 0,
        pitch: threeD ? 55 : 0,
      );
    });
    _lastCamPoint = LatLng(pos.latitude, pos.longitude);
  }

  /// Moves the camera with the driver, Waze-style: tilted, rotated to the
  /// direction of travel while navigating; north-up while browsing.
  void _followCamera({bool force = false}) {
    final map = _map;
    final pos = _pos;
    if (map == null || pos == null || !_following) return;
    if (_mode == _Mode.preview) return;

    if (_mode == _Mode.navigating) {
      final at = _drivePoint ??
          _progress?.snapped ??
          LatLng(pos.latitude, pos.longitude);
      final prev = _lastSnapped;
      final prog = _progress;
      if (_drivePoint != null) {
        _camBearing = _driveBearing; // follow the road, not GPS noise
      } else if (prog != null && prog.distanceFromRoute < 40) {
        _camBearing = prog.segmentBearing;
      } else if (pos.speed > 2 && pos.heading >= 0) {
        _camBearing = pos.heading;
      } else if (prev != null && haversine(prev, at) > 4) {
        _camBearing = bearing(prev, at);
      }
      _lastSnapped = at;
      // Professional driving view: tilted 3D, arrow in the lower part of the
      // screen so you see more road ahead, zooming out at higher speeds.
      final kmh = (pos.speed * 3.6).clamp(0, 140).toDouble();
      var zoom = AppSettings.autoZoom
          ? (17.6 - kmh / 45).clamp(15.4, 17.6).toDouble()
          : 17.0;
      var pitch = AppSettings.tripFlat ? 0.0 : AppSettings.driveTilt;
      // Junction ahead (bridge / side roads / turn): zoom in on the car so
      // the right road is clear, then zoom back out after it.
      if (prog != null && _isDecision(prog) && prog.distanceToManeuver < 260) {
        final t = 1 - prog.distanceToManeuver / 260; // 0 far → 1 at the junction
        zoom = math.max(zoom, 17.4 + 1.3 * t);
        if (!AppSettings.tripFlat) pitch = pitch - 12 * t;
      }
      final h = MediaQuery.of(context).size.height;
      map
          .easeTo(
            CameraOptions(
              center: Point(coordinates: Position(at.lng, at.lat)),
              zoom: zoom,
              bearing: _northUp ? 0 : _camBearing,
              pitch: pitch,
              padding: MbxEdgeInsets(top: h * 0.42, left: 0, bottom: 0, right: 0),
            ),
            MapAnimationOptions(duration: force ? 600 : 950),
          )
          .catchError((Object e) => debugPrint('camera: $e'));
      return;
    }

    // Browsing: follow the driver. While moving, the map turns so the
    // direction of travel is up (like during a trip); standing still it
    // keeps the last direction.
    final here = LatLng(pos.latitude, pos.longitude);
    final last = _lastCamPoint;
    final moving = pos.speed > 2.0;
    final turned = (((_browseBearing - _browseCamBearing) + 540) % 360 - 180).abs();
    if (!force &&
        last != null &&
        haversine(last, here) < (moving ? 3 : 15) &&
        turned < 6) {
      return;
    }
    _lastCamPoint = here;
    _browseCamBearing = _browseBearing;
    final h = MediaQuery.of(context).size.height;
    map
        .easeTo(
          CameraOptions(
            center: Point(coordinates: Position(here.lng, here.lat)),
            bearing: _browseHasBearing ? _browseBearing : null,
            // Arrow lower on screen while driving: more road ahead.
            padding: MbxEdgeInsets(
                top: moving ? h * 0.35 : 0, left: 0, bottom: 0, right: 0),
          ),
          MapAnimationOptions(duration: moving ? 950 : 800),
        )
        .catchError((Object e) => debugPrint('camera: $e'));
  }

  // Direction of travel while browsing (no trip), smoothed.
  double _browseBearing = 0;
  double _browseCamBearing = 0;
  bool _browseHasBearing = false;
  LatLng? _browsePrev;
  PuckBearing? _puckMode;

  void _updateBrowseBearing(geo.Position p) {
    final here = LatLng(p.latitude, p.longitude);
    double? target;
    if (p.speed > 2.0 && p.heading >= 0 && p.speedAccuracy < 3) {
      target = p.heading;
    } else if (_browsePrev != null && haversine(_browsePrev!, here) > 8 &&
        p.speed > 1.0) {
      target = bearing(_browsePrev!, here);
    }
    if (_browsePrev == null || haversine(_browsePrev!, here) > 8) {
      _browsePrev = here;
    }
    if (target != null) {
      if (!_browseHasBearing) {
        _browseBearing = target;
        _browseHasBearing = true;
      } else {
        final d = ((target - _browseBearing) + 540) % 360 - 180;
        _browseBearing = (_browseBearing + d * 0.6 + 360) % 360;
      }
    }
    // Arrow direction: GPS course while driving, phone compass when still.
    final mode = p.speed > 1.5 ? PuckBearing.COURSE : PuckBearing.HEADING;
    if (mode != _puckMode) {
      _puckMode = mode;
      _map?.location
          .updateSettings(LocationComponentSettings(puckBearing: mode))
          .catchError((Object _) {});
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  // ---------------------------------------------------------------------------
  // UI

  @override
  Widget build(BuildContext context) {
    final speedKmh = ((_pos?.speed ?? 0) * 3.6).clamp(0, 400).toDouble();
    final nav = _mode == _Mode.navigating;
    final prog = _progress;

    return Scaffold(
      body: Stack(
        children: [
          MapWidget(
            key: const ValueKey('map'),
            styleUri: MapboxStyles.STANDARD,
            viewport: _viewport,
            onMapCreated: _onMapCreated,
            onStyleLoadedListener: _onStyleLoaded,
            onLongTapListener: _onLongTap,
            onScrollListener: _onScroll,
            onMapIdleListener: (_) => _refreshPlaces(),
            onCameraChangeListener: _onCameraChanged,
          ),

          // ---- Top area
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_mode == _Mode.browse) _searchBar(),
                  if (_mode == _Mode.browse) _categoriesRow(),
                  if (_mode == _Mode.browse && Favorites.items.isNotEmpty)
                    _favoritesRow(),
                  if (_mode == _Mode.preview) _previewHeader(),
                  if (nav && _engine != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _banner(prog)),
                        const SizedBox(width: 10),
                        NavCompass(
                          mapBearing: _mapBearing,
                          northUp: _northUp,
                          onTap: () {
                            setState(() => _northUp = !_northUp);
                            _followNow();
                            _toast(_northUp
                                ? tr('الشمال للأعلى', 'North up')
                                : tr('اتجاه القيادة للأعلى', 'Heading up'));
                          },
                        ),
                      ],
                    ),
                  if (nav && _laneNow != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: LaneAlertChip(
                          text: _laneText(_laneNow!), distance: _laneNowDist),
                    ),
                  if (nav && _rerouting)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Center(
                        child: Chip(
                          avatar: const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2)),
                          label: Text(tr('جارٍ إيجاد أفضل طريق…',
                              'Finding the best route…')),
                        ),
                      ),
                    ),
                  if (nav && _alertReport != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Center(
                        child: ReportAlert(
                            report: _alertReport!, distance: _alertDistance),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // ---- Right-side buttons
          Positioned(
            right: 14,
            bottom: nav ? 200 : (_mode == _Mode.preview ? 300 : 36),
            child: Column(
              children: [
                if (!nav) ...[
                  FloatingActionButton.small(
                    heroTag: 'traffic',
                    backgroundColor:
                        AppSettings.traffic ? const Color(0xFF2ECC71) : Colors.white,
                    tooltip: tr('الزحام', 'Traffic'),
                    onPressed: () {
                      AppSettings.traffic = !AppSettings.traffic;
                      AppSettings.save();
                      if (_map != null) _applyTraffic(_map!.style);
                      setState(() {});
                    },
                    child: Icon(Icons.traffic,
                        color: AppSettings.traffic ? Colors.white : Colors.black87),
                  ),
                  const SizedBox(height: 12),
                ],
                if (!nav && (!_following || _mode == _Mode.preview))
                  FloatingActionButton.small(
                    heroTag: 'recenter',
                    backgroundColor: Colors.white,
                    onPressed: _recenter,
                    child: const Icon(Icons.my_location, color: Colors.black87),
                  ),
                if (nav) ...[
                  const SizedBox(height: 12),
                  NavSquareButton(
                    onTap: _toggleVehicle,
                    tooltip: tr('سهم / سيارة', 'Arrow / car'),
                    icon: AppSettings.vehicle == Vehicle.car
                        ? Icons.navigation
                        : Icons.directions_car,
                  ),
                ],
                const SizedBox(height: 12),
                FloatingActionButton(
                  heroTag: 'report',
                  backgroundColor: const Color(0xFFFF9800),
                  onPressed: _addReport,
                  tooltip: tr('إبلاغ', 'Report'),
                  child: const Icon(Icons.campaign, color: Colors.white, size: 30),
                ),
              ],
            ),
          ),

          // ---- Left trip buttons: 3D, map lighting, recenter
          if (nav)
            PositionedDirectional(
              start: 14,
              bottom: 200,
              child: Column(
                children: [
                  NavSquareButton(
                    icon: Icons.camera_alt,
                    label: 'AR',
                    tooltip: tr('الكاميرا مع الاتجاهات', 'Camera with directions'),
                    onTap: _openAr,
                  ),
                  const SizedBox(height: 12),
                  NavSquareButton(
                    icon: Icons.view_in_ar,
                    label: AppSettings.tripFlat ? '2D' : '3D',
                    active: !AppSettings.tripFlat,
                    tooltip: tr('عرض ثلاثي / مسطح', '3D / flat view'),
                    onTap: () {
                      setState(() => AppSettings.tripFlat = !AppSettings.tripFlat);
                      AppSettings.save();
                      _followNow();
                    },
                  ),
                  const SizedBox(height: 12),
                  NavSquareButton(
                    icon: Icons.layers,
                    tooltip: tr('إضاءة الخريطة', 'Map lighting'),
                    onTap: _cycleTripLook,
                  ),
                  const SizedBox(height: 12),
                  NavSquareButton(
                    icon: Icons.gps_fixed,
                    active: _following,
                    tooltip: tr('تتبّع موقعي', 'Follow me'),
                    onTap: _recenter,
                  ),
                ],
              ),
            ),

          // ---- "Still there?"
          if (nav && _confirmReport != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 210,
              child: ConfirmReportCard(
                report: _confirmReport!,
                onAnswer: (yes) {
                  final r = _confirmReport!;
                  _confirmTimer?.cancel();
                  setState(() => _confirmReport = null);
                  _reports.vote(r, stillThere: yes);
                },
              ),
            ),

          // ---- Bottom panels
          if (nav && prog != null)
            Align(
              alignment: Alignment.bottomCenter,
              child: EtaBar(
                durationLeft: prog.durationRemaining,
                distanceLeft: prog.distanceRemaining,
                speedKmh: speedKmh,
                limitKmh: prog.speedLimitKmh,
                tolerance: AppSettings.speedWarning
                    ? AppSettings.speedTolerance
                    : 999,
                muted: _voice.muted,
                onStop: _stopNavigation,
                onToggleMute: _toggleVoice,
              ),
            ),
          if (nav && prog == null)
            Align(
              alignment: Alignment.bottomCenter,
              child: EtaBar(
                durationLeft: _engine?.route.duration ?? 0.0,
                distanceLeft: _engine?.route.distance ?? 0.0,
                speedKmh: speedKmh,
                muted: _voice.muted,
                onStop: _stopNavigation,
                onToggleMute: _toggleVoice,
              ),
            ),
          if (_mode == _Mode.preview)
            Align(alignment: Alignment.bottomCenter, child: _previewPanel()),
        ],
      ),
    );
  }

  Widget _banner(NavProgress? prog) {
    final steps = _engine!.route.steps;
    final idx = steps.isEmpty
        ? -1
        : (prog?.stepIndex ?? 0).clamp(0, steps.length - 1).toInt();
    final step = idx < 0 ? null : steps[idx];
    final street =
        idx >= 0 && idx + 1 < steps.length ? steps[idx + 1].name : '';
    var lanes = prog?.banner?.lanes ?? const <LaneInfo>[];
    if (lanes.isEmpty && idx >= 0 && idx + 1 < steps.length) {
      lanes = steps[idx + 1].approachLanes;
    }
    return ManeuverBanner(
      lanes: lanes,
      street: street,
      banner: prog?.banner,
      fallbackStep: step,
      distance: prog?.distanceToManeuver ?? step?.distance ?? 0.0,
      thenStep: prog?.nextStep,
    );
  }

  Widget _searchBar() {
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(30),
      color: Colors.white,
      child: InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: _openSearch,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 6, 6, 6),
          child: Row(
            children: [
              const Icon(Icons.search, color: Colors.black54),
              const SizedBox(width: 12),
              Expanded(
                child: Text(tr('إلى أين؟', 'Where to?'),
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Colors.black54)),
              ),
              IconButton(
                onPressed: _openSettings,
                icon: const Icon(Icons.settings),
                tooltip: tr('الإعدادات', 'Settings'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _toggleVoice() {
    AppSettings.voice = !AppSettings.voice;
    AppSettings.save(); // _onSettingsChanged applies it
  }

  Future<void> _toggleLanguage() async {
    await L10n.setArabic(!L10n.ar);
    await _voice.init(); // switch the voice language too
    if (mounted) setState(() {});
  }


  /// Restaurants, cafés, malls… under the search bar: opens the nearest ones.
  Widget _categoriesRow() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final c in placeCategories)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ActionChip(
                  elevation: 3,
                  backgroundColor: Colors.white,
                  avatar: Text(c.emoji, style: const TextStyle(fontSize: 15)),
                  label: Text(L10n.ar ? c.nameAr : c.nameEn,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  onPressed: () => _openSearch(c.id),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _favoritesRow() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final f in Favorites.items)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: GestureDetector(
                  onLongPress: () => _editFavorite(f),
                  child: ActionChip(
                    elevation: 3,
                    backgroundColor: Colors.white,
                    avatar: Icon(_favIcon(f.name), size: 18, color: kBrand),
                    label: Text(f.name,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    onPressed: () => _previewRoutesTo(f),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  IconData _favIcon(String name) {
    final n = name.toLowerCase();
    if (n.contains('بيت') || n.contains('منزل') || n.contains('home')) {
      return Icons.home;
    }
    if (n.contains('عمل') || n.contains('دوام') || n.contains('work')) {
      return Icons.work;
    }
    return Icons.star;
  }

  Future<String?> _askFavName(String initial) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('حفظ في المفضلة', 'Save to favourites')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: c,
              autofocus: true,
              decoration: InputDecoration(labelText: tr('الاسم', 'Name')),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              for (final s in [tr('البيت', 'Home'), tr('العمل', 'Work')])
                ActionChip(label: Text(s), onPressed: () => c.text = s),
            ]),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('إلغاء', 'Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim()),
              child: Text(tr('حفظ', 'Save'))),
        ],
      ),
    );
  }

  Future<void> _toggleFavorite() async {
    final d = _destination;
    if (d == null) return;
    if (Favorites.contains(d)) {
      await Favorites.remove(d);
      _toast(tr('أُزيل من المفضلة', 'Removed from favourites'));
    } else {
      final name = await _askFavName(d.name);
      if (name == null || name.isEmpty) return;
      await Favorites.add(d, name);
      _toast(tr('تم الحفظ في المفضلة', 'Saved to favourites'));
    }
    if (mounted) setState(() {});
  }

  Future<void> _editFavorite(Place f) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              title: Text(f.name,
                  style: const TextStyle(fontWeight: FontWeight.w800))),
          ListTile(
              leading: const Icon(Icons.edit),
              title: Text(tr('إعادة التسمية', 'Rename')),
              onTap: () => Navigator.pop(ctx, 'rename')),
          ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: Text(tr('حذف من المفضلة', 'Remove from favourites')),
              onTap: () => Navigator.pop(ctx, 'delete')),
        ]),
      ),
    );
    if (action == 'delete') {
      await Favorites.remove(f);
    } else if (action == 'rename') {
      final name = await _askFavName(f.name);
      if (name != null && name.isNotEmpty) await Favorites.rename(f, name);
    }
    if (mounted) setState(() {});
  }

  Widget _previewHeader() {
    final d = _destination;
    final fav = d != null && Favorites.contains(d);
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(18),
      color: Colors.white,
      child: ListTile(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _cancelPreview,
        ),
        title: Text(d?.name ?? '',
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: (d?.address ?? '').isEmpty
            ? null
            : Text(d!.address, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: IconButton(
          icon: Icon(fav ? Icons.star : Icons.star_border,
              color: fav ? Colors.amber.shade700 : Colors.black54, size: 30),
          tooltip: tr('حفظ في المفضلة', 'Save to favourites'),
          onPressed: _toggleFavorite,
        ),
      ),
    );
  }

  Widget _previewPanel() {
    return Material(
      elevation: 12,
      color: Colors.white,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: _loadingRoute
              ? const SizedBox(
                  height: 120,
                  child: Center(child: CircularProgressIndicator()))
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < _routes.length && i < 3; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: RouteOptionTile(
                          route: _routes[i],
                          selected: i == _selected,
                          fastest: _routes.length > 1 &&
                              _routes[i].duration ==
                                  _routes
                                      .map((r) => r.duration)
                                      .reduce((a, b) => a < b ? a : b),
                          onTap: () => _selectRoute(i),
                        ),
                      ),
                    // Route line colour for this trip
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Text(tr('لون الخط', 'Line colour'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600)),
                          const Spacer(),
                          for (final col in routeColors)
                            GestureDetector(
                              onTap: () {
                                setState(() => AppSettings.routeColor = col);
                                AppSettings.save();
                                _drawRoutes();
                              },
                              child: Container(
                                width: 30,
                                height: 30,
                                margin:
                                    const EdgeInsetsDirectional.only(start: 8),
                                decoration: BoxDecoration(
                                  color: Color(col),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppSettings.routeColor == col
                                        ? Colors.black87
                                        : Colors.white,
                                    width: AppSettings.routeColor == col ? 3 : 2,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                        blurRadius: 3, color: Colors.black26)
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: kBrand,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        textStyle: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                      onPressed: _routes.isEmpty ? null : _startNavigation,
                      icon: const Icon(Icons.navigation),
                      label: Text(tr('انطلق', 'Go now')),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}


class _LaneEvent {
  final double along; // meters along the route
  final String kind; // merge | onramp | laneEnds
  final String side; // left | right | ''
  const _LaneEvent(this.along, this.kind, this.side);
}
