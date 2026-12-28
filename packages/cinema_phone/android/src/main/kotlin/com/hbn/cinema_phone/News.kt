package com.hbn.cinema_phone

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/** Notifications about new episodes and coming matches, one for each. */
internal object News {
    const val KEY = "absolute_cinema.title"
    const val ID = 1
    private const val EPISODES = "episodes"
    private const val MATCHES = "matches"

    @SuppressLint("MissingPermission") // Asked for in the app; without it nothing is shown.
    fun show(context: Context, key: String, title: String, text: String) {
        val manager = NotificationManagerCompat.from(context)
        if (!manager.areNotificationsEnabled()) return
        val match = key.startsWith("match:")
        val channel = if (match) MATCHES else EPISODES
        manager.createNotificationChannel(NotificationChannelCompat
            .Builder(channel, if (match) NotificationManagerCompat.IMPORTANCE_HIGH else NotificationManagerCompat.IMPORTANCE_DEFAULT)
            .setName(if (match) "مباريات فرقي" else "حلقات جديدة").build())
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)!!
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            // Makes each series' intent its own; the extra alone would be shared.
            .setData(Uri.fromParts("series", key, null))
            .putExtra(KEY, key)
        val press = PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        manager.notify(key, ID, NotificationCompat.Builder(context, channel)
            .setSmallIcon(R.drawable.cinema_mark).setColor(0xFFA80F1A.toInt())
            .setContentTitle(title).setContentText(text)
            .setContentIntent(press).setAutoCancel(true).build())
    }
}
