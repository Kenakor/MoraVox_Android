package com.moravox.moravox

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity permet la lecture écran éteint (service de lecture).
class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Contrôle avant publication : l'émulateur lance l'appli avec
        // « --es verif <N> » ; sans cet extra, rien ne change pour Kena.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "moravox/verif")
            .setMethodCallHandler { call, result ->
                if (call.method == "demande") result.success(intent?.getStringExtra("verif"))
                else result.notImplemented()
            }
    }
}
