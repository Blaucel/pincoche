package com.pincoche.app

import android.Manifest
import android.annotation.SuppressLint
import android.app.Application
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import androidx.core.content.ContextCompat
import org.json.JSONObject

class PincocheApplication : Application() {
    companion object {
        private const val PREFS_NAME = "FlutterSharedPreferences"
        private const val KEY_CONNECTED_DEVICES = "flutter.pincoche_bt_connected_devices"
        private const val KEY_LAST_EVENT = "flutter.pincoche_bt_last_event"
        private const val KEY_WAKELOCK_ACTIVE = "flutter.pincoche_wakelock_active"
        private const val KEY_WAKELOCK_RENEW = "flutter.pincoche_wakelock_renew_ms"
        private const val KEY_DEVICE_MODEL = "flutter.pincoche_device_model"
        private const val WAKELOCK_TIMEOUT_MS = 90L * 60L * 1000L
    }

    private val wakeLockGuard = Any()
    private var drivingWakeLock: PowerManager.WakeLock? = null
    private var prefListener: SharedPreferences.OnSharedPreferenceChangeListener? = null

    private val bluetoothReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val action = intent?.action ?: return
            val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

            if (action == BluetoothAdapter.ACTION_STATE_CHANGED) {
                val state = intent.getIntExtra(
                    BluetoothAdapter.EXTRA_STATE,
                    BluetoothAdapter.ERROR,
                )
                if (state == BluetoothAdapter.STATE_OFF ||
                    state == BluetoothAdapter.STATE_TURNING_OFF
                ) {
                    prefs.edit().putString(KEY_CONNECTED_DEVICES, "{}").apply()
                }
                return
            }

            if (action != BluetoothDevice.ACTION_ACL_CONNECTED &&
                action != BluetoothDevice.ACTION_ACL_DISCONNECTED
            ) {
                return
            }

            val device: BluetoothDevice? =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(
                        BluetoothDevice.EXTRA_DEVICE,
                        BluetoothDevice::class.java,
                    )
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                }

            if (device == null) return

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                ContextCompat.checkSelfPermission(
                    this@PincocheApplication,
                    Manifest.permission.BLUETOOTH_CONNECT,
                ) != PackageManager.PERMISSION_GRANTED
            ) {
                return
            }

            val address = try {
                device.address
            } catch (_: SecurityException) {
                null
            } ?: return

            val deviceName = try {
                device.name ?: address
            } catch (_: SecurityException) {
                address
            }

            val connected = try {
                val raw = prefs.getString(KEY_CONNECTED_DEVICES, "{}") ?: "{}"
                JSONObject(raw)
            } catch (_: Exception) {
                JSONObject()
            }

            val eventType = if (action == BluetoothDevice.ACTION_ACL_CONNECTED) {
                connected.put(address, deviceName)
                "connected"
            } else {
                connected.remove(address)
                "disconnected"
            }

            val lastEvent = JSONObject().apply {
                put("type", eventType)
                put("address", address)
                put("name", deviceName)
                put("timestamp_ms", System.currentTimeMillis())
            }

            prefs.edit()
                .putString(KEY_CONNECTED_DEVICES, connected.toString())
                .putString(KEY_LAST_EVENT, lastEvent.toString())
                .apply()
        }
    }

    @SuppressLint("WakelockTimeout")
    private fun syncDrivingWakeLock(prefs: SharedPreferences) {
        val active = try {
            prefs.getBoolean(KEY_WAKELOCK_ACTIVE, false)
        } catch (_: Exception) {
            false
        }
        synchronized(wakeLockGuard) {
            if (active) {
                val wl = drivingWakeLock ?: (getSystemService(Context.POWER_SERVICE) as? PowerManager)
                    ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "pincoche:driving_wakelock")
                    ?.apply { setReferenceCounted(false) }
                    ?.also { drivingWakeLock = it }
                if (wl != null) {
                    try {
                        wl.acquire(WAKELOCK_TIMEOUT_MS)
                    } catch (_: Exception) {
                    }
                }
            } else {
                val wl = drivingWakeLock
                if (wl != null && wl.isHeld) {
                    try {
                        wl.release()
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val deviceLabel = "Android · ${Build.MANUFACTURER} ${Build.MODEL}".trim()
        prefs.edit().putString(KEY_DEVICE_MODEL, deviceLabel).apply()

        syncDrivingWakeLock(prefs)
        val listener = SharedPreferences.OnSharedPreferenceChangeListener { sp, key ->
            if (key == KEY_WAKELOCK_ACTIVE || key == KEY_WAKELOCK_RENEW) {
                syncDrivingWakeLock(sp)
            }
        }
        prefListener = listener
        prefs.registerOnSharedPreferenceChangeListener(listener)

        val filter = IntentFilter().apply {
            addAction(BluetoothDevice.ACTION_ACL_CONNECTED)
            addAction(BluetoothDevice.ACTION_ACL_DISCONNECTED)
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(bluetoothReceiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                registerReceiver(bluetoothReceiver, filter)
            }
        } catch (_: Exception) {
        }
    }
}
