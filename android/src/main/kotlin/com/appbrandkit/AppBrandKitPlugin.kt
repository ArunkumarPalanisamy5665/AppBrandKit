package com.appbrandkit

import android.app.Activity
import android.app.ActivityOptions
import android.app.AlarmManager
import android.app.Application
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

class AppBrandKitPlugin : FlutterPlugin, MethodCallHandler, Application.ActivityLifecycleCallbacks {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var hasPendingIcon = false
    private var pendingIconName: String? = null
    private var startedActivities = 0

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        (context as? Application)?.registerActivityLifecycleCallbacks(this)
        channel = MethodChannel(binding.binaryMessenger, "app_brand_kit")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        (context as? Application)?.unregisterActivityLifecycleCallbacks(this)
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "isSupported" -> result.success(true)
            "getCurrentIcon" -> {
                if (hasPendingIcon) {
                    result.success(pendingIconName)
                } else {
                    result.success(getCurrentIconName())
                }
            }
            "setIcon" -> {
                val iconName = call.argument<String?>("iconName")
                val restart = call.argument<Boolean>("restart") ?: false
                try {
                    if (restart) {
                        hasPendingIcon = false
                        pendingIconName = null
                        setAlternateIcon(iconName, restart = true)
                    } else {
                        queueAlternateIcon(iconName)
                    }
                    result.success(null)
                } catch (e: Exception) {
                    result.error("SET_ICON_FAILED", e.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {}
    override fun onActivityStarted(activity: Activity) {
        startedActivities++
    }
    override fun onActivityResumed(activity: Activity) {}
    override fun onActivityPaused(activity: Activity) {}
    override fun onActivityStopped(activity: Activity) {
        startedActivities = maxOf(0, startedActivities - 1)
    }
    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}
    override fun onActivityDestroyed(activity: Activity) {
        if (hasPendingIcon && activity.isFinishing) {
            flushPendingIcon()
        }
    }

    private fun queueAlternateIcon(iconName: String?) {
        val aliases = getRegisteredAliases(context)
        if (iconName != null && iconName.isNotEmpty() && !aliases.contains(iconName)) {
            throw IllegalArgumentException("Unknown alternate icon '$iconName'. Registered: $aliases")
        }
        val normalized = if (iconName.isNullOrEmpty()) null else iconName
        pendingIconName = normalized
        hasPendingIcon = true
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_HAS_PENDING, true)
            .putString(KEY_PENDING_ICON, normalized)
            .apply()
        try {
            context.startService(Intent(context, AppBrandKitTaskService::class.java))
        } catch (_: Exception) {
        }
    }

    private fun flushPendingIcon() {
        val target = pendingIconName
        hasPendingIcon = false
        pendingIconName = null
        clearPendingPrefs(context)
        try {
            applyAlternateIcon(context, target, restart = false)
        } catch (_: Exception) {
        }
    }

    private fun getRegisteredAliases(): List<String> = getRegisteredAliases(context)

    private fun getCurrentIconName(): String? {
        val pm = context.packageManager
        val pkgName = context.packageName
        val aliases = getRegisteredAliases(context)
        for (alias in aliases) {
            val cn = ComponentName(pkgName, "$pkgName.AppBrandAlias_$alias")
            if (pm.getComponentEnabledSetting(cn) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
                return alias
            }
        }
        return null
    }

    private fun setAlternateIcon(iconName: String?, restart: Boolean = false) {
        clearPendingPrefs(context)
        applyAlternateIcon(context, iconName, restart)
    }

    companion object {
        private const val PREFS_NAME = "app_brand_kit_prefs"
        private const val KEY_HAS_PENDING = "has_pending_icon"
        private const val KEY_PENDING_ICON = "pending_icon_name"

        private fun clearPendingPrefs(ctx: Context) {
            ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .remove(KEY_HAS_PENDING)
                .remove(KEY_PENDING_ICON)
                .apply()
        }

        fun flushPendingFromPrefs(ctx: Context) {
            val prefs = ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (!prefs.getBoolean(KEY_HAS_PENDING, false)) return
            val target = prefs.getString(KEY_PENDING_ICON, null)
            clearPendingPrefs(ctx)
            try {
                applyAlternateIcon(ctx, target, restart = false)
            } catch (_: Exception) {
            }
        }

        private fun getRegisteredAliases(ctx: Context): List<String> {
            val pm = ctx.packageManager
            val pkgName = ctx.packageName
            val appInfo = pm.getApplicationInfo(pkgName, PackageManager.GET_META_DATA)
            val raw = appInfo.metaData?.getString("app_brand_kit.aliases") ?: ""
            return raw.split(",").map { it.trim() }.filter { it.isNotEmpty() }
        }

        private fun applyAlternateIcon(ctx: Context, iconName: String?, restart: Boolean = false) {
            val pm = ctx.packageManager
            val pkgName = ctx.packageName
            val aliases = getRegisteredAliases(ctx)
            val defaultCn = ComponentName(pkgName, "$pkgName.AppBrandAlias_default")

            val isDefault = iconName == null || iconName.isEmpty()
            if (!isDefault && !aliases.contains(iconName)) {
                throw IllegalArgumentException("Unknown alternate icon '$iconName'. Registered: $aliases")
            }

            val targetCn = if (isDefault) defaultCn else ComponentName(pkgName, "$pkgName.AppBrandAlias_$iconName")
            pm.setComponentEnabledSetting(
                targetCn,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP
            )

            if (restart) {
                val launchIntent = Intent.makeMainActivity(targetCn).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                }
                val piFlags = PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_IMMUTABLE
                val pendingIntent = PendingIntent.getActivity(ctx, 1001, launchIntent, piFlags)
                val alarm = ctx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                alarm?.set(AlarmManager.RTC, System.currentTimeMillis() + 600, pendingIntent)
            }

            if (!isDefault) {
                pm.setComponentEnabledSetting(
                    defaultCn,
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP
                )
            }
            for (alias in aliases) {
                if (isDefault || alias != iconName) {
                    val cn = ComponentName(pkgName, "$pkgName.AppBrandAlias_$alias")
                    pm.setComponentEnabledSetting(
                        cn,
                        PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                        PackageManager.DONT_KILL_APP
                    )
                }
            }
        }
    }
}
