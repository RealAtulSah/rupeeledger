package com.rupeeledger.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

class QuickAddWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        val netWorth = widgetData.getString("net_worth", "₹0.00") ?: "₹0.00"
        val todaySpend = widgetData.getString("today_spend", "₹0.00") ?: "₹0.00"
        val monthSpend = widgetData.getString("month_spend", "₹0.00") ?: "₹0.00"

        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.quick_add_widget).apply {
                setTextViewText(R.id.tv_net_worth, netWorth)
                setTextViewText(R.id.tv_today_spend, todaySpend)
                setTextViewText(R.id.tv_month_spend, monthSpend)

                setOnClickPendingIntent(
                    R.id.widget_root,
                    createLaunchIntent(context, requestCode = 100, uri = null)
                )
                setOnClickPendingIntent(
                    R.id.btn_expense,
                    createLaunchIntent(
                        context,
                        requestCode = 101,
                        uri = Uri.parse("rupeeledger://quick-add?type=expense")
                    )
                )
                setOnClickPendingIntent(
                    R.id.btn_income,
                    createLaunchIntent(
                        context,
                        requestCode = 102,
                        uri = Uri.parse("rupeeledger://quick-add?type=income")
                    )
                )
                setOnClickPendingIntent(
                    R.id.btn_transfer,
                    createLaunchIntent(
                        context,
                        requestCode = 103,
                        uri = Uri.parse("rupeeledger://quick-add?type=transfer")
                    )
                )
            }
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }

    private fun createLaunchIntent(
        context: Context,
        requestCode: Int,
        uri: Uri?
    ): PendingIntent {
        val intent = if (uri != null) {
            Intent(Intent.ACTION_VIEW, uri, context, MainActivity::class.java)
        } else {
            Intent(context, MainActivity::class.java)
        }.apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }

        val mutabilityFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE
        } else {
            0
        }

        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or mutabilityFlag
        )
    }
}
