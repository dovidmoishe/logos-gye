package app.withlogos.reader

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.accessibility.AccessibilityManager
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

internal fun appPauseEnabled(context: Context) =
    context.getSystemService(AccessibilityManager::class.java).getEnabledAccessibilityServiceList(-1).any {
        ComponentName.unflattenFromString(it.id) == ComponentName(context, PauseService::class.java)
    }

internal object ProtectionCheckIn {
    private const val periodic = 381
    private const val immediate = 382
    private const val activeKey = "monitoredInstallation"
    @Volatile private var enrollmentVersion = 0L
    private fun prefs(context: Context) = context.getSharedPreferences("logos", 0)
    private fun active(context: Context) = prefs(context).getString(activeKey, null)
    private fun scheduler(context: Context) = context.getSystemService(JobScheduler::class.java)
    private fun job(context: Context, id: Int) = JobInfo.Builder(id, ComponentName(context, ProtectionJob::class.java))
        .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPersisted(true)

    fun token(account: Account, installation: String): String {
        val key = "gapToken.$installation"
        return account.vault.get(key) ?: UUID.randomUUID().toString().also { account.vault.set(key, it) }
    }
    @Synchronized fun activate(context: Context, installation: String) {
        enrollmentVersion++
        prefs(context).edit().putString(activeKey, installation).apply()
        changed(context)
    }
    @Synchronized fun stop(context: Context) {
        enrollmentVersion++
        prefs(context).edit().remove(activeKey).apply()
        scheduler(context).cancel(periodic)
        scheduler(context).cancel(immediate)
    }
    @Synchronized fun changed(context: Context) {
        if (active(context) == null) return
        val scheduler = scheduler(context)
        if (scheduler.getPendingJob(periodic) == null) {
            scheduler.schedule(job(context, periodic).setPeriodic(6 * 60 * 60 * 1000L).build())
        }
        if (scheduler.getPendingJob(immediate) == null) scheduler.schedule(job(context, immediate).build())
    }

    // An approved tunnel may be starting after boot or recovering from a temporary failure.
    internal fun status(configured: Boolean, running: Boolean, pauseRequired: Boolean, pauseEnabled: Boolean): String? =
        when {
            !configured || (pauseRequired && !pauseEnabled) -> "off"
            running -> "on"
            else -> null
        }

    fun report(context: Context, cancelled: AtomicBoolean): Boolean {
        val version = enrollmentVersion
        val installation = active(context) ?: return true
        val token = Vault(context).get("gapToken.$installation") ?: return false
        val path = "device/protection"
        val permission = Api.request(path, token = token) as JSONObject
        if (cancelled.get() || version != enrollmentVersion) return true
        if (!permission.getBoolean("enrolled")) {
            synchronized(this) { if (version == enrollmentVersion) stop(context) }
            return true
        }
        if (!permission.getBoolean("active")) return true
        val prefs = prefs(context)
        val pauseRequired = listOf("pauseApps", "pauseCategories").any { !prefs.getStringSet(it, emptySet()).isNullOrEmpty() }
        val state = status(prefs.contains("dnsMode"), DnsTunnel.running,
            pauseRequired, pauseRequired && appPauseEnabled(context)) ?: return false
        if (!cancelled.get() && version == enrollmentVersion) Api.request(path, fields("status" to state), token)
        return true
    }
}

class ProtectionJob : JobService() {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val jobs = mutableMapOf<Int, AtomicBoolean>()
    override fun onStartJob(params: JobParameters): Boolean {
        val cancelled = AtomicBoolean()
        jobs[params.jobId] = cancelled
        worker.execute {
            val success = runCatching { ProtectionCheckIn.report(this, cancelled) }.getOrDefault(false)
            main.post {
                if (jobs[params.jobId] === cancelled) {
                    jobs.remove(params.jobId)
                    jobFinished(params, !success)
                }
            }
        }
        return true
    }
    override fun onStopJob(params: JobParameters): Boolean {
        jobs.remove(params.jobId)?.set(true)
        return true
    }
    override fun onDestroy() {
        jobs.values.forEach { it.set(true) }
        jobs.clear()
        worker.shutdownNow()
        super.onDestroy()
    }
}
