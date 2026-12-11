package com.aicelliq.taiz

import com.aicelliq.taiz.car.CarBridge
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Flutter activity + the "taiz/car" channel that feeds Android Auto. */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "taiz/car")
        CarBridge.onStopRequested = {
            try {
                channel.invokeMethod("stop", null)
            } catch (_: Exception) {
            }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    (call.arguments as? Map<*, *>)?.let { CarBridge.update(it) }
                    result.success(null)
                }
                "route" -> {
                    CarBridge.setRoute(call.arguments)
                    result.success(null)
                }
                "stop" -> {
                    CarBridge.clear()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
