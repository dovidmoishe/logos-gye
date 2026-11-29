package app.withlogos.reader

import android.app.*
import android.content.*
import java.time.DayOfWeek
import java.time.ZonedDateTime
import java.time.temporal.TemporalAdjusters

class Reminder : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) DnsTunnel.restore(context)
        if (!context.getSharedPreferences("logos", 0).getBoolean("reminder", false)) return
        if (intent.action == "app.withlogos.CHECK_IN") {
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel("weekly", "Weekly check-in", NotificationManager.IMPORTANCE_DEFAULT))
            val open = PendingIntent.getActivity(context, 0, Intent(context, ReaderActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
            manager.notify(81, Notification.Builder(context, "weekly").setSmallIcon(R.drawable.notification_shield)
                .setContentTitle("Logos").setContentText("Time for a check-in.").setContentIntent(open).setAutoCancel(true).build())
        }
        set(context, true)
    }
    companion object {
        fun set(context: Context, enabled: Boolean) {
            context.getSharedPreferences("logos", 0).edit().putBoolean("reminder", enabled).apply()
            val alarm = context.getSystemService(AlarmManager::class.java)
            val event = PendingIntent.getBroadcast(context, 1, Intent(context, Reminder::class.java).setAction("app.withlogos.CHECK_IN"), PendingIntent.FLAG_IMMUTABLE)
            alarm.cancel(event)
            if (!enabled) return
            val now = ZonedDateTime.now()
            var due = now.with(TemporalAdjusters.nextOrSame(DayOfWeek.SUNDAY)).withHour(18).withMinute(0).withSecond(0).withNano(0)
            if (!due.isAfter(now)) due = due.plusWeeks(1)
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due.toInstant().toEpochMilli(), event)
        }
    }
}
