package com.hbn.cinema_phone

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri

/** Shows a notification at a set time. Android may move it by some minutes to save the battery. */
class Reminder : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        // Kept back by a sleeping phone until the match is long over: no news any more.
        if (System.currentTimeMillis() - intent.getLongExtra("at", 0) > 60 * 60 * 1000) return
        News.show(context, intent.getStringExtra("key") ?: return, intent.getStringExtra("title") ?: return, intent.getStringExtra("text") ?: "")
    }

    companion object {
        private const val KEPT = "cinema_reminders"

        /** Replaces every reminder set before. */
        fun set(context: Context, all: List<Map<String, Any>>) {
            val alarms = context.getSystemService(AlarmManager::class.java)
            val kept = context.getSharedPreferences(KEPT, Context.MODE_PRIVATE)
            for (key in kept.getStringSet("keys", emptySet())!!) alarms.cancel(intent(context, key, null))
            val keys = mutableSetOf<String>()
            for (r in all) {
                val at = (r["at"] as Number).toLong()
                if (at <= System.currentTimeMillis()) continue
                val key = r["key"] as String
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent(context, key, r))
                keys += key
            }
            kept.edit().putStringSet("keys", keys).apply()
        }

        private fun intent(context: Context, key: String, about: Map<String, Any>?): PendingIntent {
            val i = Intent(context, Reminder::class.java).setData(Uri.fromParts("reminder", key, null))
            if (about != null) i.putExtra("key", key).putExtra("title", about["title"] as String)
                .putExtra("text", about["text"] as String).putExtra("at", (about["at"] as Number).toLong())
            return PendingIntent.getBroadcast(context, 0, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
    }
}
