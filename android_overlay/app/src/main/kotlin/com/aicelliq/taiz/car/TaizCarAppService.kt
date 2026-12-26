package com.aicelliq.taiz.car

import android.content.Intent
import androidx.car.app.CarAppService
import androidx.car.app.CarContext
import androidx.car.app.Screen
import androidx.car.app.Session
import androidx.car.app.SessionInfo
import androidx.car.app.model.Action
import androidx.car.app.model.ActionStrip
import androidx.car.app.model.CarIcon
import androidx.car.app.model.DateTimeWithZone
import androidx.car.app.model.Distance
import androidx.car.app.model.Template
import androidx.car.app.navigation.NavigationManager
import androidx.car.app.navigation.NavigationManagerCallback
import androidx.car.app.navigation.model.Maneuver
import androidx.car.app.navigation.model.MessageInfo
import androidx.car.app.navigation.model.NavigationTemplate
import androidx.car.app.navigation.model.RoutingInfo
import androidx.car.app.navigation.model.Step
import androidx.car.app.navigation.model.TravelEstimate
import androidx.car.app.validation.HostValidator
import androidx.core.graphics.drawable.IconCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import com.aicelliq.taiz.R
import com.mapbox.geojson.FeatureCollection
import com.mapbox.geojson.LineString
import com.mapbox.geojson.Point
import com.mapbox.maps.CameraOptions
import com.mapbox.maps.MapboxExperimental
import com.mapbox.maps.Style
import com.mapbox.maps.extension.androidauto.MapboxCarMap
import com.mapbox.maps.extension.androidauto.MapboxCarMapObserver
import com.mapbox.maps.extension.androidauto.MapboxCarMapSurface
import com.mapbox.maps.extension.androidauto.mapboxMapInstaller
import com.mapbox.maps.extension.style.layers.addLayer
import com.mapbox.maps.extension.style.layers.generated.lineLayer
import com.mapbox.maps.extension.style.sources.addSource
import com.mapbox.maps.extension.style.sources.generated.GeoJsonSource
import com.mapbox.maps.extension.style.sources.generated.geoJsonSource
import com.mapbox.maps.extension.style.sources.getSourceAs
import com.mapbox.maps.ImageHolder
import com.mapbox.maps.plugin.LocationPuck2D
import com.mapbox.maps.plugin.PuckBearing
import com.mapbox.maps.plugin.locationcomponent.location
import java.util.TimeZone
import kotlin.math.roundToInt

/** Entry point Android Auto binds to. */
class TaizCarAppService : CarAppService() {
    override fun createHostValidator(): HostValidator =
        HostValidator.ALLOW_ALL_HOSTS_VALIDATOR

    @Suppress("OVERRIDE_DEPRECATION")
    override fun onCreateSession(): Session = TaizSession()

    override fun onCreateSession(sessionInfo: SessionInfo): Session = TaizSession()
}

@OptIn(MapboxExperimental::class)
class TaizSession : Session() {
    private val carMap: MapboxCarMap = mapboxMapInstaller().install()

    override fun onCreateScreen(intent: Intent): Screen = TaizNavScreen(carContext, carMap)
}

/** Map + turn card + ETA on the car display, mirroring the phone trip. */
@OptIn(MapboxExperimental::class)
class TaizNavScreen(
    carContext: CarContext,
    carMap: MapboxCarMap,
) : Screen(carContext) {

    private var surface: MapboxCarMapSurface? = null
    private var style: Style? = null
    private var drawnRouteVersion = -1
    private var navStarted = false
    private val navManager: NavigationManager =
        carContext.getCarService(NavigationManager::class.java)

    private val bridgeListener: () -> Unit = { onBridgeChanged() }

    private val mapObserver = object : MapboxCarMapObserver {
        override fun onAttached(mapboxCarMapSurface: MapboxCarMapSurface) {
            surface = mapboxCarMapSurface
            val mapSurface = mapboxCarMapSurface.mapSurface
            mapSurface.location.updateSettings {
                enabled = true
                puckBearingEnabled = true
                puckBearing = PuckBearing.COURSE
                locationPuck = LocationPuck2D(
                    topImage = ImageHolder.from(R.drawable.car_puck),
                    bearingImage = ImageHolder.from(R.drawable.car_puck),
                )
            }
            @Suppress("DEPRECATION")
            mapSurface.getMapboxMap().loadStyle(Style.STANDARD) { loaded ->
                style = loaded
                drawnRouteVersion = -1
                renderMap()
            }
        }

        override fun onDetached(mapboxCarMapSurface: MapboxCarMapSurface) {
            surface = null
            style = null
        }
    }

    init {
        mapboxMapInstaller(carMap).onCreated(mapObserver).install()
        navManager.setNavigationManagerCallback(object : NavigationManagerCallback {
            override fun onStopNavigation() {
                CarBridge.onStopRequested?.invoke()
            }
        })
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onCreate(owner: LifecycleOwner) {
                CarBridge.addListener(bridgeListener)
            }

            override fun onDestroy(owner: LifecycleOwner) {
                CarBridge.removeListener(bridgeListener)
                if (navStarted) {
                    navManager.navigationEnded()
                    navStarted = false
                }
            }
        })
    }

    private fun onBridgeChanged() {
        if (CarBridge.active && !navStarted) {
            try {
                navManager.navigationStarted()
                navStarted = true
            } catch (_: Exception) {
            }
        } else if (!CarBridge.active && navStarted) {
            navManager.navigationEnded()
            navStarted = false
        }
        renderMap()
        invalidate()
    }

    private fun renderMap() {
        val s = surface ?: return
        val st = style
        if (st != null && drawnRouteVersion != CarBridge.routeVersion) {
            drawnRouteVersion = CarBridge.routeVersion
            val route = CarBridge.route
            val existing = st.getSourceAs<GeoJsonSource>(ROUTE_SOURCE)
            if (existing == null) {
                st.addSource(geoJsonSource(ROUTE_SOURCE) {
                    if (route.size >= 2) {
                        geometry(LineString.fromLngLats(route))
                    } else {
                        featureCollection(FeatureCollection.fromFeatures(emptyList()))
                    }
                })
                st.addLayer(lineLayer(ROUTE_LAYER, ROUTE_SOURCE) {
                    lineColor("#2F80ED")
                    lineWidth(10.0)
                })
            } else if (route.size >= 2) {
                existing.geometry(LineString.fromLngLats(route))
            } else {
                existing.featureCollection(FeatureCollection.fromFeatures(emptyList()))
            }
        }
        if (CarBridge.hasPosition) {
            val nav = CarBridge.active
            @Suppress("DEPRECATION")
            s.mapSurface.getMapboxMap().setCamera(
                CameraOptions.Builder()
                    .center(Point.fromLngLat(CarBridge.lng, CarBridge.lat))
                    .zoom(if (nav) 16.5 else 15.0)
                    .bearing(if (nav) CarBridge.bearing else 0.0)
                    .pitch(if (nav) 45.0 else 0.0)
                    .build()
            )
        }
    }

    override fun onGetTemplate(): Template {
        val builder = NavigationTemplate.Builder()
        if (CarBridge.active) {
            val stop = Action.Builder()
                .setTitle(if (CarBridge.arabic) "إيقاف" else "Stop")
                .setOnClickListener { CarBridge.onStopRequested?.invoke() }
                .build()
            builder.setActionStrip(ActionStrip.Builder().addAction(stop).build())

            val (type, iconRes) = maneuverFor(CarBridge.maneuverType, CarBridge.modifier)
            val maneuver = Maneuver.Builder(type)
                .setIcon(
                    CarIcon.Builder(IconCompat.createWithResource(carContext, iconRes)).build()
                )
                .build()
            val cue = CarBridge.instruction.ifBlank { if (CarBridge.arabic) "تابع" else "Continue" }
            val step = Step.Builder(cue).setManeuver(maneuver).build()
            builder.setNavigationInfo(
                RoutingInfo.Builder()
                    .setCurrentStep(step, distance(CarBridge.distanceToTurn))
                    .build()
            )
            val secs = CarBridge.secondsLeft.coerceAtLeast(0.0)
            val arrival = DateTimeWithZone.create(
                System.currentTimeMillis() + (secs * 1000).toLong(),
                TimeZone.getDefault()
            )
            builder.setDestinationTravelEstimate(
                TravelEstimate.Builder(distance(CarBridge.distanceLeft), arrival)
                    .setRemainingTimeSeconds(secs.toLong())
                    .build()
            )
        } else {
            val info = Action.Builder().setTitle("Taiz").setOnClickListener { }.build()
            builder.setActionStrip(ActionStrip.Builder().addAction(info).build())
            builder.setNavigationInfo(
                MessageInfo.Builder(
                    if (CarBridge.arabic) "ابدأ رحلة في تطبيق ودّيني على هاتفك"
                    else "Start a trip in Waddini on your phone"
                ).build()
            )
        }
        return builder.build()
    }

    private fun distance(meters: Double): Distance {
        return if (meters >= 1000) {
            Distance.create((meters / 100).roundToInt() / 10.0, Distance.UNIT_KILOMETERS)
        } else {
            Distance.create(((meters / 10).roundToInt() * 10).toDouble(), Distance.UNIT_METERS)
        }
    }

    private fun maneuverFor(type: String, modifier: String): Pair<Int, Int> {
        if (type == "arrive") return Maneuver.TYPE_DESTINATION to R.drawable.car_arrive
        return when (modifier) {
            "left" -> Maneuver.TYPE_TURN_NORMAL_LEFT to R.drawable.car_left
            "right" -> Maneuver.TYPE_TURN_NORMAL_RIGHT to R.drawable.car_right
            "slight left" -> Maneuver.TYPE_TURN_SLIGHT_LEFT to R.drawable.car_left
            "slight right" -> Maneuver.TYPE_TURN_SLIGHT_RIGHT to R.drawable.car_right
            "sharp left" -> Maneuver.TYPE_TURN_SHARP_LEFT to R.drawable.car_left
            "sharp right" -> Maneuver.TYPE_TURN_SHARP_RIGHT to R.drawable.car_right
            "uturn" -> Maneuver.TYPE_U_TURN_LEFT to R.drawable.car_uturn
            else -> Maneuver.TYPE_STRAIGHT to R.drawable.car_straight
        }
    }

    private companion object {
        const val ROUTE_SOURCE = "taiz-route"
        const val ROUTE_LAYER = "taiz-route-line"
    }
}
