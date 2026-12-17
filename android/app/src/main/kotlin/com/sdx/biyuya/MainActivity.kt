package com.sdx.biyuya

import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.sdx.biyuya.widget.ExpenseWidget

class MainActivity : FlutterActivity() {

    // Deep links are handled in Dart via app_links. Returning the raw ACTION_VIEW
    // data URI here makes GoRouter treat it as the initial location (no routes)
    // and duplicates navigation with app_links.
    override fun getInitialRoute(): String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // MethodChannel over Pigeon on purpose: one fire-and-forget method, and the
        // low-level channel is still the documented option in Flutter 3.50 — Pigeon
        // only pays for itself with multiple typed methods.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIDGET_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != METHOD_REFRESH) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                // Best-effort: never surface a widget render failure to Dart as an error.
                try {
                    ExpenseWidget.refreshAll(this)
                } catch (e: Exception) {
                    Log.e(TAG, "widget refresh failed", e)
                }
                result.success(null)
            }
    }

    private companion object {
        // Must match MethodChannel('biyuya/widget') in widget_daily_total_sync.dart.
        const val WIDGET_CHANNEL = "biyuya/widget"
        const val METHOD_REFRESH = "refresh"
        const val TAG = "MainActivity"
    }
}
