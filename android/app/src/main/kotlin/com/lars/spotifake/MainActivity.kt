package com.lars.spotifake

import android.content.ActivityNotFoundException
import android.content.Intent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Launcher-Activity (im Manifest als .MainActivity deklariert).
 * Erbt von AudioServiceActivity (audio_service-Standard-Setup),
 * Verhalten wie die bisher direkt deklarierte Plugin-Activity.
 *
 * Zusätzlich Channel für den Sport-Modus (v5.3.0 Punkt 15):
 * App per Paketname starten, ohne neue Dependency. Dart-Seite
 * in lib/utilities/sport_mode.dart (_openPackage).
 */
class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SPORT_APP_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openPackage" -> {
                        val packageName = call.argument<String>("package")
                        result.success(
                            packageName != null && openPackage(packageName),
                        )
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * App per Paketname öffnen. false, wenn nicht installiert
     * oder keine startbare Activity vorhanden.
     */
    private fun openPackage(packageName: String): Boolean {
        // 1) Launcher-Intent über den PackageManager (klappt für
        //    im Manifest <queries> deklarierte Pakete).
        try {
            val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
            if (launchIntent != null) {
                launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(launchIntent)
                return true
            }
        } catch (_: Exception) {
            // Weiter mit Weg 2.
        }
        // 2) ACTION_MAIN + setPackage direkt starten: braucht
        //    keine Package-Visibility (kein <queries>-Eintrag),
        //    wichtig für eigene Paketname-Eingaben. Wirft
        //    ActivityNotFoundException, wenn nicht installiert.
        return try {
            val intent = Intent(Intent.ACTION_MAIN).apply {
                setPackage(packageName)
                addCategory(Intent.CATEGORY_LAUNCHER)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: Exception) {
            false
        }
    }

    companion object {
        private const val SPORT_APP_CHANNEL = "spotifree/sport_app"
    }
}
