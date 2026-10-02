package com.saitech.pos_scanner

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.credaerp.pos/whatsapp"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method != "shareInvoice") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val filePath = call.argument<String>("filePath")
                val phone = call.argument<String>("phone")
                    ?.filter { it.isDigit() }
                    ?.let { if (it.length == 10) "91$it" else it }
                val message = call.argument<String>("message") ?: ""
                if (filePath.isNullOrBlank() || phone.isNullOrBlank()) {
                    result.success(false)
                    return@setMethodCallHandler
                }

                try {
                    val file = File(filePath)
                    if (!file.exists() || !file.canRead() || file.length() == 0L) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val uri = FileProvider.getUriForFile(
                        this,
                        "${applicationContext.packageName}.fileprovider",
                        file
                    )
                    val intent = Intent(Intent.ACTION_SEND).apply {
                        // Use the concrete document MIME type. With */*,
                        // WhatsApp may route this as a text share and omit the
                        // PDF stream when a customer JID is supplied.
                        type = "application/pdf"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        putExtra(Intent.EXTRA_TEXT, message)
                        putExtra("android.intent.extra.TEXT", message)
                        // WhatsApp uses this caption extra on some Android
                        // versions when a document is shared directly.
                        putExtra("caption", message)
                        putExtra("jid", "$phone@s.whatsapp.net")
                        clipData = ClipData.newRawUri("Invoice PDF", uri)
                        setPackage("com.whatsapp")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(intent)
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.success(false)
                } catch (e: Exception) {
                    result.error("WHATSAPP_SHARE_FAILED", e.message, null)
                }
            }
    }
}
