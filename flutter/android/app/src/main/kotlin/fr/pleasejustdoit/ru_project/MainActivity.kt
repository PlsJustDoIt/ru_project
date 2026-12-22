package fr.pleasejustdoit.ru_project

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity: FlutterActivity() {
    private val notificationManager: NotificationManager
        get() = getSystemService(NOTIFICATION_SERVICE) as NotificationManager

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Importance haute : bandeau et son, comme une messagerie.
            notificationManager.createNotificationChannel(
                NotificationChannel(
                    getString(R.string.notification_channel_id),
                    getString(R.string.notification_channel_name),
                    NotificationManager.IMPORTANCE_HIGH,
                )
            )
        }
    }

    /** L'appli est à l'écran : ses notifications n'ont plus lieu d'être. */
    override fun onResume() {
        super.onResume()
        notificationManager.cancelAll()
    }
}
