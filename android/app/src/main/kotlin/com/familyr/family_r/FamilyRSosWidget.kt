package com.familyr.family_r

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * One-tap red EMERGENCY SOS widget for the Android home screen.
 * Tapping the widget launches MainActivity with the ACTION_SOS intent which
 * immediately triggers the Family-R SOS alarm in Flutter.
 */
class FamilyRSosWidget : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.family_r_sos_widget)
            val intent = Intent(context, MainActivity::class.java).apply {
                action = ACTION_SOS
                putExtra(EXTRA_SOS_TRIGGER, true)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                widgetId,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.family_r_sos_widget_root, pendingIntent)
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    companion object {
        const val ACTION_SOS = "com.familyr.family_r.ACTION_SOS"
        const val EXTRA_SOS_TRIGGER = "sos_trigger"
    }
}
