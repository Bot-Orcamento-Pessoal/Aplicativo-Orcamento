package com.example.app_orcamento

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var canal: MethodChannel? = null
    private var destinoPendente: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        destinoPendente = intent?.getStringExtra("destino")
        intent?.removeExtra("destino")
        canal = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/widget")
        canal?.setMethodCallHandler { call, result ->
            if (call.method == "destinoInicial") {
                val d = destinoPendente
                destinoPendente = null
                result.success(d)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val d = intent.getStringExtra("destino")
        if (d != null) {
            intent.removeExtra("destino")
            canal?.invokeMethod("destino", d)
        }
    }
}
