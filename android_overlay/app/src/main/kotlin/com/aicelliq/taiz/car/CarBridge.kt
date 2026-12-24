package com.aicelliq.taiz.car

import com.mapbox.geojson.Point

/**
 * Shared state between the Flutter app (phone) and the Android Auto screen.
 * Flutter pushes updates through the "taiz/car" MethodChannel; the car
 * screen listens and redraws. Everything runs on the main thread.
 */
object CarBridge {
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

    var route: List<Point> = emptyList()
    var routeVersion = 0

    var onStopRequested: (() -> Unit)? = null

    private val listeners = LinkedHashSet<() -> Unit>()

    fun addListener(l: () -> Unit) {
        listeners.add(l)
    }

    fun removeListener(l: () -> Unit) {
        listeners.remove(l)
    }

    private fun notifyListeners() {
        for (l in listeners.toList()) {
            try {
                l()
            } catch (_: Exception) {
            }
        }
    }

    private fun num(v: Any?): Double = (v as? Number)?.toDouble() ?: 0.0

    fun update(m: Map<*, *>) {
        active = m["active"] as? Boolean ?: false
        instruction = m["instruction"] as? String ?: ""
        distanceToTurn = num(m["distanceToTurn"])
        maneuverType = m["maneuverType"] as? String ?: ""
        modifier = m["modifier"] as? String ?: ""
        distanceLeft = num(m["distanceLeft"])
        secondsLeft = num(m["secondsLeft"])
        if (m["lat"] != null && m["lng"] != null) {
            lat = num(m["lat"])
            lng = num(m["lng"])
            hasPosition = true
        }
        bearing = num(m["bearing"])
        arabic = (m["lang"] as? String ?: "ar") == "ar"
        notifyListeners()
    }

    /** Route as a flat list [lng, lat, lng, lat, ...]. */
    fun setRoute(arg: Any?) {
        val flat: List<Double> = when (arg) {
            is DoubleArray -> arg.toList()
            is List<*> -> arg.map { num(it) }
            else -> emptyList()
        }
        val pts = ArrayList<Point>(flat.size / 2)
        var i = 0
        while (i + 1 < flat.size) {
            pts.add(Point.fromLngLat(flat[i], flat[i + 1]))
            i += 2
        }
        route = pts
        routeVersion++
        notifyListeners()
    }

    fun clear() {
        active = false
        instruction = ""
        route = emptyList()
        routeVersion++
        notifyListeners()
    }
}
