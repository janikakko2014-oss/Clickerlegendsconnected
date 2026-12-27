package app.lifehub.mobile

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class LifeHubWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { id -> update(context, manager, id) }
    }

    companion object {
        fun update(context: Context, manager: AppWidgetManager = AppWidgetManager.getInstance(context), id: Int? = null) {
            val prefs = context.getSharedPreferences("lifehub_native", Context.MODE_PRIVATE)
            val steps = prefs.getInt("daily_steps", 0)
            val views = RemoteViews(context.packageName, R.layout.lifehub_widget).apply {
                setTextViewText(R.id.widget_time, SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date()))
                setTextViewText(R.id.widget_date, SimpleDateFormat("EEE, d MMM", Locale.getDefault()).format(Date()))
                setTextViewText(R.id.widget_steps, "%,d steps today".format(Locale.getDefault(), steps))
                val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                launch?.let { setOnClickPendingIntent(R.id.widget_root, android.app.PendingIntent.getActivity(context, 0, it, android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE)) }
            }
            if (id == null) manager.updateAppWidget(android.content.ComponentName(context, LifeHubWidgetProvider::class.java), views)
            else manager.updateAppWidget(id, views)
        }
    }
}
