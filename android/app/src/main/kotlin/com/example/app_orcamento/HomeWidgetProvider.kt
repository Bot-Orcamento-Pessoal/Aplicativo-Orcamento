package com.example.app_orcamento

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

class HomeWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_layout).apply {
                val entradaIntent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("meuorcamento://entrada"))
                setOnClickPendingIntent(R.id.btn_entrada, entradaIntent)
                val gastoIntent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("meuorcamento://gasto"))
                setOnClickPendingIntent(R.id.btn_gasto, gastoIntent)
            }
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
