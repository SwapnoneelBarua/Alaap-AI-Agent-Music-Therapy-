package com.alaap.alaap_app

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

/**
 * Hosts the Flutter UI and an optional ambient-light EventChannel.
 *
 * Extends FlutterFragmentActivity (required by the health package for Android 14+
 * Health Connect permission flows). Ambient light is optional: emulators without a
 * light sensor receive a clean "UNAVAILABLE" error on the Dart side.
 */
class MainActivity : FlutterFragmentActivity() {
    private var sensorManager: SensorManager? = null
    private var listener: SensorEventListener? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.alaap.alaap_app/ambient_light"
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                val manager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
                val sensor = manager?.getDefaultSensor(Sensor.TYPE_LIGHT)
                if (manager == null || sensor == null) {
                    events?.error("UNAVAILABLE", "No ambient light sensor on this device.", null)
                    return
                }
                val sensorListener = object : SensorEventListener {
                    override fun onSensorChanged(event: SensorEvent) {
                        events?.success(event.values.firstOrNull()?.toDouble() ?: 0.0)
                    }

                    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
                        // No-op.
                    }
                }
                sensorManager = manager
                listener = sensorListener
                manager.registerListener(sensorListener, sensor, SensorManager.SENSOR_DELAY_NORMAL)
            }

            override fun onCancel(arguments: Any?) {
                listener?.let { sensorManager?.unregisterListener(it) }
                listener = null
                sensorManager = null
            }
        })
    }
}
