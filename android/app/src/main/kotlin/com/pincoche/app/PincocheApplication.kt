package com.pincoche.app

import android.Manifest
import android.app.Application
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import org.json.JSONObject

class PincocheApplication : Application() {
    companion object {
        private const val PREFS_NAME = "FlutterSharedPreferences"
        private const val KEY_CONNECTED_DEVICES = "flutter.pincoche_bt_connected_devices"
        private const val KEY_LAST_EVENT = "flutter.pincoche_bt_last_event"
    }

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

    override fun onCreate() {
        super.onCreate()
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
