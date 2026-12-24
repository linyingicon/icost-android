package com.icost.icost_flutter

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * 有数桌面 4×2 小组件（今日支出 / 本月支出 / 账户余额 + 快捷记账）。
 *
 * 隐私约束：Dart 侧 HomeWidgetBridge.buildSnapshot 在隐私遮罩开启时只推送
 * `****` 且真实金额为 null；这里再兜一层——隐私开启时强制只显示 `****`，
 * 并且绝不把真实金额写入磁盘（SharedPreferences 只存脱敏文案）。
 */
class YouShuWidgetProvider : AppWidgetProvider() {

    companion object {
        private const val PREFS = "youshu_widget"
        private const val KEY_TODAY = "today_text"
        private const val KEY_MONTH = "month_text"
        private const val KEY_BALANCE = "balance_text"
        private const val KEY_PRIVACY = "privacy"
        private const val KEY_PENDING_ACTION = "pending_action"
        const val ACTION_BUTTON = "com.youshu.app.widget.BUTTON"
        const val EXTRA_ACTION = "action"

        /** 由 MainActivity 的 com.youshu.app/widget 通道调用：
         *  保存快照并把最新文案推送到所有已添加的桌面小组件。 */
        fun saveSnapshot(context: Context, data: Map<*, *>) {
            val privacy = data["privacy"] != false
            val today = if (privacy) "****" else (data["todayExpenseText"] as? String ?: "****")
            val month = if (privacy) "****" else (data["monthExpenseText"] as? String ?: "****")
            val balance = if (privacy) "****" else (data["balanceText"] as? String ?: "****")
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putBoolean(KEY_PRIVACY, privacy)
                .putString(KEY_TODAY, today)
                .putString(KEY_MONTH, month)
                .putString(KEY_BALANCE, balance)
                .apply()
            updateAll(context)
        }

        /** 取出并清空启动时挂起的快捷记账动作（quick_expense / quick_income）。 */
        fun consumePendingAction(context: Context): String? {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val action = prefs.getString(KEY_PENDING_ACTION, "")
            if (!action.isNullOrEmpty()) {
                prefs.edit().remove(KEY_PENDING_ACTION).apply()
                return action
            }
            return null
        }

        /** 把快捷记账动作投递给已运行的 Dart 侧；返回 true 表示已消费。 */
        fun dispatchAction(context: Context, action: String): Boolean {
            if (MainActivity.deliverWidgetAction(action)) return true
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString(KEY_PENDING_ACTION, action)
                .apply()
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java).apply {
                    this.action = Intent.ACTION_MAIN
                    addCategory(Intent.CATEGORY_LAUNCHER)
                }
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            context.startActivity(launch)
            return false
        }

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, YouShuWidgetProvider::class.java))
            if (ids.isEmpty()) return
            val views = buildViews(context)
            for (id in ids) {
                manager.updateAppWidget(id, views)
            }
        }

        private fun buildViews(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val privacy = prefs.getBoolean(KEY_PRIVACY, true)
            val views = RemoteViews(context.packageName, R.layout.widget_today)
            views.setTextViewText(R.id.tv_today, prefs.getString(KEY_TODAY, "****"))
            views.setTextViewText(R.id.tv_month, prefs.getString(KEY_MONTH, "****"))
            views.setTextViewText(R.id.tv_balance, prefs.getString(KEY_BALANCE, "****"))
            views.setTextViewText(R.id.tv_privacy, if (privacy) "隐私遮罩" else "")

            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java)
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            val openApp = PendingIntent.getActivity(
                context, 0, launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, openApp)
            views.setOnClickPendingIntent(R.id.btn_expense, buttonIntent(context, "quick_expense", 1))
            views.setOnClickPendingIntent(R.id.btn_income, buttonIntent(context, "quick_income", 2))
            return views
        }

        private fun buttonIntent(context: Context, action: String, code: Int): PendingIntent {
            val intent = Intent(context, YouShuWidgetProvider::class.java).apply {
                this.action = ACTION_BUTTON
                putExtra(EXTRA_ACTION, action)
            }
            return PendingIntent.getBroadcast(
                context, code, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val views = buildViews(context)
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, views)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_BUTTON) {
            val action = intent.getStringExtra(EXTRA_ACTION) ?: ""
            if (action.isNotEmpty()) dispatchAction(context, action)
            return
        }
        super.onReceive(context, intent)
    }
}
