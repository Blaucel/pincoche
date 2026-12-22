package com.pincoche.app

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import kotlin.math.min

class MainActivity : FlutterActivity() {
    companion object {
        private const val PHOTO_PICKER_CHANNEL = "com.pincoche.app/photo_picker"
        private const val DEVICE_BRIDGE_CHANNEL = "com.pincoche.app/device_bridge"
        private const val REQUEST_PICK_AVATAR = 4091
    }

    private var pendingPhotoResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PHOTO_PICKER_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method == "pickAvatarPhoto") {
                pendingPhotoResult?.success(null)
                pendingPhotoResult = result
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "image/*"
                }
                @Suppress("DEPRECATION")
                startActivityForResult(intent, REQUEST_PICK_AVATAR)
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DEVICE_BRIDGE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isIgnoringBatteryOptimizations" -> {
                    val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                    result.success(pm?.isIgnoringBatteryOptimizations(packageName) ?: true)
                }
                "requestIgnoreBatteryOptimizations" -> {
                    openBatteryOptimizationSettings()
                    result.success(null)
                }
                "getBondedBluetoothDevices" -> {
                    result.success(readBondedBluetoothDevices())
                }
                "openAppDetailsSettings" -> {
                    openAppDetailsSettings()
                    result.success(null)
                }
                "openLocationSettings" -> {
                    openLocationSettings()
                    result.success(null)
                }
                "openNotificationSettings" -> {
                    openNotificationSettings()
                    result.success(null)
                }
                "getPermissionDiagnostics" -> {
                    result.success(readPermissionDiagnostics())
                }
                "shareTextLog" -> {
                    val text = call.argument<String>("text") ?: ""
                    val filename = call.argument<String>("filename") ?: "pincoche-logs.txt"
                    shareTextLog(text, filename)
                    result.success(null)
                }
                "getDeviceLabel" -> {
                    result.success("Android · ${Build.MANUFACTURER} ${Build.MODEL}".trim())
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun openAppDetailsSettings() {
        try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:$packageName"),
            )
            startActivity(intent)
        } catch (_: Exception) {
        }
    }

    private fun openLocationSettings() {
        try {
            startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
        } catch (_: Exception) {
            openAppDetailsSettings()
        }
    }

    private fun openNotificationSettings() {
        try {
            val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            }
            startActivity(intent)
        } catch (_: Exception) {
            openAppDetailsSettings()
        }
    }

    private fun readPermissionDiagnostics(): Map<String, Boolean> {
        val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        val locationServiceEnabled = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                lm?.isLocationEnabled ?: false
            } else {
                @Suppress("DEPRECATION")
                (lm?.isProviderEnabled(LocationManager.GPS_PROVIDER) == true) ||
                    (lm?.isProviderEnabled(LocationManager.NETWORK_PROVIDER) == true)
            }
        } catch (_: Exception) {
            false
        }

        val fineGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        val coarseGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        val backgroundGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.ACCESS_BACKGROUND_LOCATION,
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            fineGranted || coarseGranted
        }
        val activityGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.ACTIVITY_RECOGNITION,
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
        val notificationsGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED &&
                NotificationManagerCompat.from(this).areNotificationsEnabled()
        } else {
            NotificationManagerCompat.from(this).areNotificationsEnabled()
        }
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
        val ignoringBattery = pm?.isIgnoringBatteryOptimizations(packageName) ?: true
        val btGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.BLUETOOTH_CONNECT,
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }

        return mapOf(
            "locationServiceEnabled" to locationServiceEnabled,
            "fineLocationGranted" to fineGranted,
            "coarseLocationGranted" to coarseGranted,
            "backgroundLocationGranted" to backgroundGranted,
            "activityRecognitionGranted" to activityGranted,
            "notificationsGranted" to notificationsGranted,
            "ignoringBatteryOptimizations" to ignoringBattery,
            "bluetoothConnectGranted" to btGranted,
        )
    }

    private fun shareTextLog(text: String, filename: String) {
        try {
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_SUBJECT, filename)
                putExtra(Intent.EXTRA_TEXT, text)
            }
            val chooser = Intent.createChooser(sendIntent, "Exportar registro de pinCoche")
            startActivity(chooser)
        } catch (_: Exception) {
        }
    }

    @SuppressLint("BatteryLife")
    private fun openBatteryOptimizationSettings() {
        try {
            val intent = Intent(
                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                Uri.parse("package:$packageName"),
            )
            startActivity(intent)
        } catch (_: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            } catch (_: Exception) {
            }
        }
    }

    private fun readBondedBluetoothDevices(): List<Map<String, String>> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.BLUETOOTH_CONNECT,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return emptyList()
        }
        return try {
            val manager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            val bonded = manager?.adapter?.bondedDevices ?: emptySet()
            bonded.mapNotNull { dev ->
                val addr = dev.address ?: return@mapNotNull null
                val name = (dev.name ?: addr).trim().ifEmpty { addr }
                mapOf("address" to addr, "name" to name)
            }.sortedBy { it["name"]?.lowercase() ?: "" }
        } catch (_: SecurityException) {
            emptyList()
        } catch (_: Exception) {
            emptyList()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_PICK_AVATAR) {
            val pending = pendingPhotoResult
            pendingPhotoResult = null
            if (pending != null) {
                val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
                pending.success(uri?.let { decodeSquareAvatarJpeg(it) })
            }
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun decodeSquareAvatarJpeg(uri: Uri): ByteArray? {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            contentResolver.openInputStream(uri)?.use { stream ->
                BitmapFactory.decodeStream(stream, null, bounds)
            }
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

            var sampleSize = 1
            val minDim = min(bounds.outWidth, bounds.outHeight)
            while ((minDim / (sampleSize * 2)) >= 256) {
                sampleSize *= 2
            }

            val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
            val decoded = contentResolver.openInputStream(uri)?.use { stream ->
                BitmapFactory.decodeStream(stream, null, decodeOpts)
            } ?: return null

            val side = min(decoded.width, decoded.height)
            val startX = (decoded.width - side) / 2
            val startY = (decoded.height - side) / 2
            val cropped = Bitmap.createBitmap(decoded, startX, startY, side, side)
            if (cropped !== decoded) decoded.recycle()

            val scaled = if (side == 256) {
                cropped
            } else {
                Bitmap.createScaledBitmap(cropped, 256, 256, true).also {
                    if (it !== cropped) cropped.recycle()
                }
            }

            val out = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, 82, out)
            scaled.recycle()
            out.toByteArray()
        } catch (_: Exception) {
            null
        }
    }
}
