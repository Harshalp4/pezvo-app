package com.pezvo.customer

import android.os.Handler
import android.os.Looper
import com.android.installreferrer.api.InstallReferrerClient
import com.android.installreferrer.api.InstallReferrerStateListener
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pezvo/install_referrer")
            .setMethodCallHandler { call, result ->
                if (call.method != "read") { result.notImplemented(); return@setMethodCallHandler }
                val client = InstallReferrerClient.newBuilder(this).build()
                val handler = Handler(Looper.getMainLooper())
                var finished = false
                fun finish(value: String?) {
                    if (finished) return
                    finished = true
                    client.endConnection()
                    result.success(value)
                }
                handler.postDelayed({ finish(null) }, 4000)
                try {
                    client.startConnection(object : InstallReferrerStateListener {
                        override fun onInstallReferrerSetupFinished(code: Int) {
                            handler.post {
                                if (!finished) {
                                    try {
                                        finish(if (code == InstallReferrerClient.InstallReferrerResponse.OK) client.installReferrer.installReferrer else null)
                                    } catch (_: Exception) { finish(null) }
                                }
                            }
                        }
                        override fun onInstallReferrerServiceDisconnected() { handler.post { finish(null) } }
                    })
                } catch (_: Exception) { finish(null) }
            }
    }
}
