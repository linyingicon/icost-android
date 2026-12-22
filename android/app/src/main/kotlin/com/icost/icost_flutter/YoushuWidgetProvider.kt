package com.icost.icost_flutter

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * v1.5.22 桌面小组件（4×2）：
 * - 展示今日支出 / 本月支出 / 账户余额，数据由 Flutter 侧（HomeWidgetBridge）通过
 *   MainActivity 的 MethodChannel（com.youshu.app/widget）写入 SharedPreferences；
 * - 默认隐私遮罩：Dart 侧在遮罩开启时只传 **** 文案并清空真实数值，这里再按
 *   privacy 标记兜底：只要 privacy=true 就强制显示 ****，绝不读取真实数值；
 * - 只注册 home_screen，不注册锁屏（keyguard）小组件；
 * - 点击整个小组件打开 App；两个按钮分别以快捷动作打开展开记账页。
 */
class YoushuWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        if (appWidgetIds.isEmpty()) return
        val views = buildViews(context)
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, views)
        }
    }

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        updateAll(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) {
            updateAll(context)
        }
    }

    companion object {
        const val PREFS = "youshu_widget"
        const val KEY_TODAY = "todayExpenseText"
        const val KEY_MONTH = "monthExpenseText"
        const val KEY_BALANCE = "balanceText"
        const val KEY_UPDATED = "updatedAt"
        const val KEY_PRIVACY = "privacy"

        /** MainActivity 读取的快捷动作 extra：quick_expense / quick_income / finance_center */
        const val EXTRA_ACTION = "youshu_widget_action"
        const val ACTION_REFRESH = "com.youshu.app.widget.REFRESH"

        private const val MASK = "****"

        /** Flutter 侧 updateWidget 传入的快照写入本地存储。 */
        fun save(context: Context, data: Map<*, *>) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val privacy = data[KEY_PRIVACY] as? Boolean ?: true
            prefs.edit()
                .putString(KEY_TODAY, data[KEY_TODAY] as? String ?: MASK)
                .putString(KEY_MONTH, data[KEY_MONTH] as? String ?: MASK)
                .putString(KEY_BALANCE, data[KEY_BALANCE] as? String ?: MASK)
                .putString(KEY_UPDATED, data[KEY_UPDATED] as? String ?: "")
                .putBoolean(KEY_PRIVACY, privacy)
                .apply()
        }

        fun buildViews(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val privacy = prefs.getBoolean(KEY_PRIVACY, true)
            val views = RemoteViews(context.packageName, R.layout.youshu_widget)

            // 兜底：privacy=true 时无论存储里是什么都只显示 ****
            val today = if (privacy) MASK else prefs.getString(KEY_TODAY, MASK) ?: MASK
            val month = if (privacy) MASK else prefs.getString(KEY_MONTH, MASK) ?: MASK
            val balance = if (privacy) MASK else prefs.getString(KEY_BALANCE, MASK) ?: MASK
            views.setTextViewText(R.id.widget_today_value, today)
            views.setTextViewText(R.id.widget_month_value, month)
            views.setTextViewText(R.id.widget_balance_value, balance)
            views.setTextViewText(
                R.id.widget_privacy_badge,
                if (privacy) "隐私遮罩 · 仅显示 ****" else "已显示真实金额"
            )
            views.setTextViewText(R.id.widget_updated, updatedLabel(prefs.getString(KEY_UPDATED, "") ?: ""))

            views.setOnClickPendingIntent(R.id.widget_root, openIntent(context, null, 100))
            views.setOnClickPendingIntent(
                R.id.widget_btn_expense,
                openIntent(context, "quick_expense", 101)
            )
            views.setOnClickPendingIntent(
                R.id.widget_btn_income,
                openIntent(context, "quick_income", 102)
            )
            return views
        }

        private fun updatedLabel(iso: String): String {
            // updatedAt 形如 2026-12-21T21:37:00.000 -> 显示「更新 21:37」
            return try {
                if (iso.length >= 16 && iso[10] == 'T') "更新 ${iso.substring(11, 16)}" else ""
            } catch (_: Exception) {
                ""
            }
        }

        private fun openIntent(context: Context, action: String?, requestCode: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                this.action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                if (action != null) putExtra(EXTRA_ACTION, action)
            }
            return PendingIntent.getActivity(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        fun updateAll(context: Context) {
            try {
                val mgr = AppWidgetManager.getInstance(context) ?: return
                val ids = mgr.getAppWidgetIds(
                    ComponentName(context, YoushuWidgetProvider::class.java)
                )
                if (ids == null || ids.isEmpty()) return
                val views = buildViews(context)
                for (id in ids) mgr.updateAppWidget(id, views)
            } catch (_: Exception) {
                // 小组件刷新失败不得影响主流程
            }
        }
    }
}