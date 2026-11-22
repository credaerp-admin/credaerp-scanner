package com.saitech.pos_scanner

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.content.FileProvider
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.credaerp.pos/whatsapp"
    private val updaterChannelName = "com.credaerp.pos/updater"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // WhatsApp sharing channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInstalledWhatsAppPackages" -> {
                        val installed = mutableListOf<String>()
                        if (isPackageInstalled("com.whatsapp.w4b")) {
                            installed.add("com.whatsapp.w4b")
                        }
                        if (isPackageInstalled("com.whatsapp")) {
                            installed.add("com.whatsapp")
                        }
                        result.success(installed)
                    }
                    "shareInvoice" -> {
                        handleShareInvoice(call.arguments as? Map<*, *>, result)
                    }
                    else -> result.notImplemented()
                }
            }

        // OTA Updater channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppVersion" -> {
                        try {
                            val pInfo = packageManager.getPackageInfo(packageName, 0)
                            val versionName = pInfo.versionName ?: "1.0.0"
                            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pInfo.longVersionCode
                            } else {
                                @Suppress("DEPRECATION")
                                pInfo.versionCode.toLong()
                            }
                            result.success(mapOf(
                                "versionName" to versionName,
                                "versionCode" to versionCode,
                                "packageName" to packageName
                            ))
                        } catch (e: Exception) {
                            result.error("VERSION_ERROR", e.message, null)
                        }
                    }
                    "canRequestPackageInstalls" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            result.success(packageManager.canRequestPackageInstalls())
                        } else {
                            result.success(true)
                        }
                    }
                    "openInstallPermissionSetting" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            try {
                                val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                                    data = Uri.parse("package:$packageName")
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("SETTING_FAILED", e.message, null)
                            }
                        } else {
                            result.success(true)
                        }
                    }
                    "installApk" -> {
                        val filePath = call.argument<String>("filePath")
                        if (filePath.isNullOrBlank()) {
                            result.error("INVALID_PATH", "File path cannot be null", null)
                            return@setMethodCallHandler
                        }
                        val file = File(filePath)
                        if (!file.exists() || !file.canRead() || file.length() == 0L) {
                            result.error("FILE_NOT_FOUND", "APK file does not exist or cannot be read", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = FileProvider.getUriForFile(
                                this,
                                "${applicationContext.packageName}.fileprovider",
                                file
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("INSTALL_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun isPackageInstalled(packageName: String): Boolean {
        return try {
            packageManager.getPackageInfo(packageName, 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }
    }

    private fun handleShareInvoice(args: Map<*, *>?, result: MethodChannel.Result) {
        val filePath = args?.get("filePath") as? String
        val rawPhone = args?.get("phone") as? String
        val phone = rawPhone
            ?.filter { it.isDigit() }
            ?.let { if (it.length == 10) "91$it" else it }
        val message = (args?.get("message") as? String) ?: ""
        val targetPackage = args?.get("targetPackage") as? String

        if (filePath.isNullOrBlank() || phone.isNullOrBlank()) {
            result.success(false)
            return
        }

        try {
            val file = File(filePath)
            if (!file.exists() || !file.canRead() || file.length() == 0L) {
                result.success(false)
                return
            }

            // Copy formal message to clipboard so cashier can paste easily if WhatsApp drops document caption
            if (message.isNotBlank()) {
                try {
                    val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                    val clip = ClipData.newPlainText("Invoice Message", message)
                    clipboard?.setPrimaryClip(clip)
                } catch (_: Exception) {}
            }

            val uri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.fileprovider",
                file
            )

            // Determine package order based on client preference and availability
            val candidates = mutableListOf<String>()
            if (!targetPackage.isNullOrBlank() && isPackageInstalled(targetPackage)) {
                candidates.add(targetPackage)
            }
            // Add alternatives if not already added
            if (isPackageInstalled("com.whatsapp.w4b") && !candidates.contains("com.whatsapp.w4b")) {
                candidates.add("com.whatsapp.w4b")
            }
            if (isPackageInstalled("com.whatsapp") && !candidates.contains("com.whatsapp")) {
                candidates.add("com.whatsapp")
            }

            if (candidates.isEmpty()) {
                // Neither WhatsApp nor WhatsApp Business installed
                result.success(false)
                return
            }

            var launched = false
            for (pkg in candidates) {
                try {
                    val intent = Intent(Intent.ACTION_SEND).apply {
                        type = "application/pdf"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        putExtra(Intent.EXTRA_TEXT, message)
                        putExtra("android.intent.extra.TEXT", message)
                        putExtra("caption", message)
                        putExtra(Intent.EXTRA_SUBJECT, file.nameWithoutExtension)
                        putExtra("jid", "$phone@s.whatsapp.net")
                        clipData = ClipData.newRawUri("Invoice PDF", uri)
                        setPackage(pkg)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(intent)
                    launched = true
                    break
                } catch (_: ActivityNotFoundException) {
                    // Try next candidate
                }
            }

            result.success(launched)
        } catch (e: Exception) {
            result.error("WHATSAPP_SHARE_FAILED", e.message, null)
        }
    }
}
