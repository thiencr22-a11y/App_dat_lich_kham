package com.example.app_dat_lich_cho_phong_kham_da_khoa

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.print.PrintManager
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var printWebView: WebView? = null
    private var pendingSave: MethodChannel.Result? = null
    private var pendingBytes: ByteArray? = null
    private val saveRequestCode = 4019

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "medora/health_print")
            .setMethodCallHandler { call, result ->
                if (call.method != "print") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val html = call.argument<String>("html")
                val title = call.argument<String>("title") ?: "Tài liệu MEDORA"
                if (html.isNullOrBlank()) {
                    result.error("EMPTY_DOCUMENT", "Phiếu khám trống.", null)
                    return@setMethodCallHandler
                }
                try {
                    printWebView?.destroy()
                    val view = WebView(this)
                    printWebView = view
                    view.webViewClient = object : WebViewClient() {
                        private var started = false

                        override fun onPageFinished(webView: WebView, url: String?) {
                            if (started) return
                            started = true
                            try {
                                val manager = getSystemService(Context.PRINT_SERVICE) as PrintManager
                                manager.print(
                                    title,
                                    webView.createPrintDocumentAdapter(title),
                                    null
                                )
                                result.success(null)
                            } catch (error: Exception) {
                                result.error("PRINT_FAILED", error.message, null)
                            }
                        }
                    }
                    view.loadDataWithBaseURL(null, html, "text/html", "UTF-8", null)
                } catch (error: Exception) {
                    result.error("PRINT_FAILED", error.message, null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "medora/document_save")
            .setMethodCallHandler { call, result ->
                if (call.method != "saveExcel") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("bytes")
                val name = call.argument<String>("name") ?: "bao-cao.xlsx"
                if (bytes == null || pendingSave != null) {
                    result.error("SAVE_UNAVAILABLE", "Không thể lưu tài liệu lúc này.", null)
                    return@setMethodCallHandler
                }
                try {
                    pendingSave = result
                    pendingBytes = bytes
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                        putExtra(Intent.EXTRA_TITLE, name)
                    }
                    startActivityForResult(intent, saveRequestCode)
                } catch (error: Exception) {
                    pendingSave = null
                    pendingBytes = null
                    result.error("SAVE_FAILED", error.message, null)
                }
            }
    }

    @Deprecated("Uses the document picker result from FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != saveRequestCode) return
        val result = pendingSave ?: return
        val bytes = pendingBytes
        pendingSave = null
        pendingBytes = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null || bytes == null) {
            result.success(false)
            return
        }
        Thread {
            try {
                val output = contentResolver.openOutputStream(uri)
                    ?: throw IllegalStateException("Không mở được tệp.")
                output.use { it.write(bytes) }
                runOnUiThread { result.success(true) }
            } catch (error: Exception) {
                runOnUiThread { result.error("SAVE_FAILED", error.message, null) }
            }
        }.start()
    }

    override fun onDestroy() {
        printWebView?.destroy()
        printWebView = null
        super.onDestroy()
    }
}
