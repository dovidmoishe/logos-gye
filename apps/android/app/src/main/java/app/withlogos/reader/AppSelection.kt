package app.withlogos.reader

import android.content.*
import android.content.pm.ResolveInfo

internal fun selectableApps(context: Context): List<ResolveInfo> {
    val pm = context.packageManager
    val homes = pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), 0)
        .map { it.activityInfo.packageName }.toSet()
    val excluded = homes + setOf(context.packageName, "com.android.settings", "com.android.systemui")
    return pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
        .filterNot { it.activityInfo.packageName in excluded }
        .distinctBy { it.activityInfo.packageName }.sortedBy { it.loadLabel(pm).toString().lowercase() }
}

internal fun selectedPackages(context: Context): Set<String> {
    val prefs = context.getSharedPreferences("logos", 0)
    val categories = prefs.getStringSet("pauseCategories", emptySet()).orEmpty()
    val selected = prefs.getStringSet("pauseApps", emptySet()).orEmpty()
    return selectableApps(context).filter {
        it.activityInfo.packageName in selected || it.activityInfo.applicationInfo.category.toString() in categories
    }.map { it.activityInfo.packageName }.toSet()
}
