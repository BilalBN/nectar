package com.crypt4bits.nectar

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/** Home-screen widget: money held, this month's spend, and quick-add buttons. */
class NectarWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.nectar_widget).apply {
                setTextViewText(R.id.held, widgetData.getString("held", "Open Nectar"))
                setTextViewText(R.id.spent, widgetData.getString("spent", ""))
                setOnClickPendingIntent(
                    R.id.voice,
                    HomeWidgetLaunchIntent.getActivity(
                        context, MainActivity::class.java, Uri.parse("nectar://add?voice=1"),
                    ),
                )
                setOnClickPendingIntent(
                    R.id.type,
                    HomeWidgetLaunchIntent.getActivity(
                        context, MainActivity::class.java, Uri.parse("nectar://add?voice=0"),
                    ),
                )
                setOnClickPendingIntent(
                    R.id.numbers,
                    HomeWidgetLaunchIntent.getActivity(
                        context, MainActivity::class.java, Uri.parse("nectar://home"),
                    ),
                )
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
