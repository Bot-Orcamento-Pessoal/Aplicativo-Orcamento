package com.example.app_orcamento

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class WidgetAtalhos : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_atalhos)
            views.setOnClickPendingIntent(R.id.btn_orcamento, abrir(context, "aba:orcamento", 1))
            views.setOnClickPendingIntent(R.id.btn_agenda, abrir(context, "aba:agenda", 2))
            views.setOnClickPendingIntent(R.id.btn_notas, abrir(context, "aba:notas", 3))
            appWidgetManager.updateAppWidget(id, views)
        }
    }

    private fun abrir(context: Context, destino: String, codigo: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
        intent.action = "com.example.app_orcamento.WIDGET_" + destino
        intent.putExtra("destino", destino)
        intent.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        return PendingIntent.getActivity(
            context,
            codigo,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}
