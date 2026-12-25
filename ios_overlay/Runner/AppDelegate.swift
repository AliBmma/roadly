import CarPlay
import Flutter
import MapKit
import MapboxMaps
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "TaizCarBridge") {
      TaizCar.shared.attach(messenger: registrar.messenger())
    }
  }
}

// MARK: - Shared trip state (phone app -> CarPlay)

/// Receives the live trip from Flutter on the "taiz/car" channel.
final class TaizCar {
  static let shared = TaizCar()

  var active = false
  var instruction = ""
  var distanceToTurn = 0.0
  var maneuverType = ""
  var modifier = ""
  var distanceLeft = 0.0
  var secondsLeft = 0.0
  var hasPosition = false
  var lat = 0.0
  var lng = 0.0
  var bearing = 0.0
  var arabic = true
  var route: [CLLocationCoordinate2D] = []
  var routeVersion = 0

  private var channel: FlutterMethodChannel?
  private var listeners: [UUID: () -> Void] = [:]

  func attach(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "taiz/car", binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "update":
        if let m = call.arguments as? [String: Any] { self.update(m) }
        result(nil)
      case "route":
        self.setRoute(call.arguments)
        result(nil)
      case "stop":
        self.clear()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    channel = ch
  }

  func addListener(_ l: @escaping () -> Void) -> UUID {
    let id = UUID()
    listeners[id] = l
    return id
  }

  func removeListener(_ id: UUID) {
    listeners.removeValue(forKey: id)
  }

  func requestStop() {
    channel?.invokeMethod("stop", arguments: nil)
  }

  private func notify() {
    for l in listeners.values { l() }
  }

  private func num(_ v: Any?) -> Double {
    return (v as? NSNumber)?.doubleValue ?? 0
  }

  private func update(_ m: [String: Any]) {
    active = (m["active"] as? Bool) ?? false
    instruction = (m["instruction"] as? String) ?? ""
    distanceToTurn = num(m["distanceToTurn"])
    maneuverType = (m["maneuverType"] as? String) ?? ""
    modifier = (m["modifier"] as? String) ?? ""
    distanceLeft = num(m["distanceLeft"])
    secondsLeft = num(m["secondsLeft"])
    if m["lat"] != nil && m["lng"] != nil {
      lat = num(m["lat"])
      lng = num(m["lng"])
      hasPosition = true
    }
    bearing = num(m["bearing"])
    arabic = ((m["lang"] as? String) ?? "ar") == "ar"
    notify()
  }

  /// Route as a flat list [lng, lat, lng, lat, ...].
  private func setRoute(_ arg: Any?) {
    var flat: [Double] = []
    if let list = arg as? [Any] {
      flat = list.map { num($0) }
    } else if let typed = arg as? FlutterStandardTypedData {
      flat = typed.data.withUnsafeBytes { Array($0.bindMemory(to: Double.self)) }
    }
    var pts: [CLLocationCoordinate2D] = []
    var i = 0
    while i + 1 < flat.count {
      pts.append(CLLocationCoordinate2D(latitude: flat[i + 1], longitude: flat[i]))
      i += 2
    }
    route = pts
    routeVersion += 1
    notify()
  }

  private func clear() {
    active = false
    instruction = ""
    route = []
    routeVersion += 1
    notify()
  }
}

// MARK: - CarPlay

/// Map + next turn + ETA on the CarPlay screen, mirroring the phone trip.
/// Needs Apple's CarPlay Navigation entitlement (com.apple.developer.carplay-maps).
class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
  private var interfaceController: CPInterfaceController?
  private var carWindow: CPWindow?
  private var mapView: MapView?
  private var mapTemplate: CPMapTemplate?
  private var session: CPNavigationSession?
  private var trip: CPTrip?
  private var currentManeuver: CPManeuver?
  private var lastInstruction = ""
  private var styleReady = false
  private var drawnRouteVersion = -1
  private var listenerId: UUID?

  func templateApplicationScene(
    _ templateApplicationScene: CPTemplateApplicationScene,
    didConnect interfaceController: CPInterfaceController,
    to window: CPWindow
  ) {
    self.interfaceController = interfaceController
    carWindow = window

    let mv = MapView(frame: window.bounds, mapInitOptions: MapInitOptions())
    mv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    mv.ornaments.options.scaleBar.visibility = .hidden
    let arrow = UIImage(systemName: "location.north.fill")?
      .withTintColor(UIColor(red: 0.12, green: 0.44, blue: 0.88, alpha: 1), renderingMode: .alwaysOriginal)
    mv.location.options.puckType = .puck2D(Puck2DConfiguration(topImage: arrow, bearingImage: arrow))
    mv.location.options.puckBearing = .course
    mv.location.options.puckBearingEnabled = true
    let vc = UIViewController()
    vc.view = mv
    window.rootViewController = vc
    mapView = mv
    mv.mapboxMap.loadStyle(.standard) { [weak self] _ in
      self?.styleReady = true
      self?.drawnRouteVersion = -1
      self?.render()
    }

    let template = CPMapTemplate()
    mapTemplate = template
    interfaceController.setRootTemplate(template, animated: true, completion: nil)

    listenerId = TaizCar.shared.addListener { [weak self] in self?.onChange() }
    onChange()
  }

  func templateApplicationScene(
    _ templateApplicationScene: CPTemplateApplicationScene,
    didDisconnect interfaceController: CPInterfaceController,
    from window: CPWindow
  ) {
    if let id = listenerId { TaizCar.shared.removeListener(id) }
    session?.finishTrip()
    session = nil
    trip = nil
    mapView = nil
    mapTemplate = nil
    self.interfaceController = nil
    carWindow = nil
  }

  private func onChange() {
    let s = TaizCar.shared
    if s.active {
      if session == nil, let template = mapTemplate, let dest = s.route.last {
        let origin = MKMapItem(placemark: MKPlacemark(
          coordinate: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lng)))
        let destination = MKMapItem(placemark: MKPlacemark(coordinate: dest))
        let choice = CPRouteChoice(
          summaryVariants: [s.arabic ? "الطريق المقترح" : "Suggested route"],
          additionalInformationVariants: [],
          selectionSummaryVariants: [])
        let t = CPTrip(origin: origin, destination: destination, routeChoices: [choice])
        trip = t
        session = template.startNavigationSession(for: t)
        lastInstruction = ""
      }
      updateManeuver()
    } else if let sess = session {
      sess.finishTrip()
      session = nil
      trip = nil
      currentManeuver = nil
    }
    updateButtons()
    render()
  }

  private func updateButtons() {
    let s = TaizCar.shared
    guard let template = mapTemplate else { return }
    if s.active {
      let stop = CPBarButton(title: s.arabic ? "إيقاف" : "Stop") { _ in
        TaizCar.shared.requestStop()
      }
      template.trailingNavigationBarButtons = [stop]
    } else {
      template.trailingNavigationBarButtons = []
    }
  }

  private func updateManeuver() {
    let s = TaizCar.shared
    guard let sess = session else { return }
    let text = s.instruction.isEmpty ? (s.arabic ? "تابع" : "Continue") : s.instruction
    let estimate = CPTravelEstimates(
      distanceRemaining: Measurement(value: max(0, s.distanceToTurn), unit: UnitLength.meters),
      timeRemaining: 0)
    if text != lastInstruction || currentManeuver == nil {
      let m = CPManeuver()
      m.instructionVariants = [text]
      m.symbolImage = UIImage(systemName: symbol(s.maneuverType, s.modifier))
      m.initialTravelEstimates = estimate
      sess.upcomingManeuvers = [m]
      currentManeuver = m
      lastInstruction = text
    } else if let m = currentManeuver {
      sess.updateEstimates(estimate, for: m)
    }
    if let t = trip {
      mapTemplate?.update(
        CPTravelEstimates(
          distanceRemaining: Measurement(value: max(0, s.distanceLeft), unit: UnitLength.meters),
          timeRemaining: max(0, s.secondsLeft)),
        for: t,
        with: .default)
    }
  }

  private func symbol(_ type: String, _ modifier: String) -> String {
    if type == "arrive" { return "mappin.circle.fill" }
    switch modifier {
    case "left", "sharp left": return "arrow.turn.up.left"
    case "right", "sharp right": return "arrow.turn.up.right"
    case "slight left": return "arrow.up.left"
    case "slight right": return "arrow.up.right"
    case "uturn": return "arrow.uturn.down"
    default: return "arrow.up"
    }
  }

  private func render() {
    guard let mv = mapView else { return }
    let s = TaizCar.shared
    if styleReady && drawnRouteVersion != s.routeVersion {
      drawnRouteVersion = s.routeVersion
      let sourceId = "taiz-route"
      let geometry: GeoJSONObject = s.route.count >= 2
        ? .geometry(.lineString(LineString(s.route)))
        : .featureCollection(FeatureCollection(features: []))
      if mv.mapboxMap.sourceExists(withId: sourceId) {
        mv.mapboxMap.updateGeoJSONSource(withId: sourceId, geoJSON: geometry)
      } else {
        var source = GeoJSONSource(id: sourceId)
        source.data = s.route.count >= 2
          ? .geometry(.lineString(LineString(s.route)))
          : .featureCollection(FeatureCollection(features: []))
        try? mv.mapboxMap.addSource(source)
        var layer = LineLayer(id: "taiz-route-line", source: sourceId)
        layer.lineColor = .constant(StyleColor(UIColor(red: 0.18, green: 0.5, blue: 0.93, alpha: 1)))
        layer.lineWidth = .constant(10)
        try? mv.mapboxMap.addLayer(layer)
      }
    }
    if s.hasPosition {
      mv.mapboxMap.setCamera(to: CameraOptions(
        center: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lng),
        zoom: s.active ? 16.5 : 15,
        bearing: s.active ? s.bearing : 0,
        pitch: s.active ? 45 : 0))
    }
  }
}
