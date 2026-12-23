package com.raha.raha_life

import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import android.app.Activity
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobService
import android.app.job.JobScheduler
import android.content.ComponentName
import io.flutter.embedding.engine.dart.DartExecutor
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class RahaBackupFiles : FileProvider()

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var driveReply: MethodChannel.Result? = null
    private val requestUnlock = 42312
    private var unlockResult: MethodChannel.Result? = null

    private fun finishUnlock(ok: Boolean) {
        val result = unlockResult
        unlockResult = null
        result?.success(ok)
    }

    @Suppress("DEPRECATION")
    private fun authenticate(reply: MethodChannel.Result) {
        if (unlockResult != null) return reply.success(false)
        val guard = getSystemService(KEYGUARD_SERVICE) as android.app.KeyguardManager
        if (!guard.isDeviceSecure) return reply.success(false)
        unlockResult = reply
        try {
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                val prompt = android.hardware.biometrics.BiometricPrompt.Builder(this)
                    .setTitle("Raha Life")
                    .setAllowedAuthenticators(
                        android.hardware.biometrics.BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        android.hardware.biometrics.BiometricManager.Authenticators.DEVICE_CREDENTIAL)
                    .build()
                prompt.authenticate(android.os.CancellationSignal(), mainExecutor,
                    object : android.hardware.biometrics.BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(result: android.hardware.biometrics.BiometricPrompt.AuthenticationResult) {
                            finishUnlock(true)
                        }
                        override fun onAuthenticationError(code: Int, message: CharSequence) {
                            finishUnlock(false)
                        }
                    })
            } else {
                val intent = guard.createConfirmDeviceCredentialIntent("Raha Life", null)
                if (intent == null) finishUnlock(false)
                else startActivityForResult(intent, requestUnlock)
            }
        } catch (_: Exception) { finishUnlock(false) }
    }

    private val requestDrive = 42311
    private val requestTree = 42310
    private val access = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    private val maxBytes = 140L * 1024 * 1024
    private val pattern = Regex("""Raha-Life-Backup-[0-9T.Z-]+\.rahabackup""")
    private val apps = mapOf("googleDrive" to "com.google.android.apps.docs",
        "dropbox" to "com.dropbox.android", "oneDrive" to "com.microsoft.skydrive")

    private var refill: MethodChannel? = null
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (ReminderRefillJob.ui === refill) ReminderRefillJob.ui = null
        refill?.setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        ReminderRefillJob.running?.finish(false)
        refill = MethodChannel(engine.dartExecutor.binaryMessenger, "com.raha.life/refill")
        ReminderRefillJob.ui = refill
        refill?.setMethodCallHandler { call, result ->
            if (call.method != "manage") result.notImplemented()
            else try {
                val jobs = getSystemService(JOB_SCHEDULER_SERVICE) as JobScheduler
                val id = 4045001
                if (call.arguments != true) {
                    jobs.cancel(id)
                    result.success(true)
                } else if (jobs.allPendingJobs.any { it.id == id }) {
                    result.success(true)
                } else {
                    val info = JobInfo.Builder(id, ComponentName(this, ReminderRefillJob::class.java))
                        .setPeriodic(6L * 60 * 60 * 1000).setPersisted(true).build()
                    result.success(jobs.schedule(info) == JobScheduler.RESULT_SUCCESS)
                }
            } catch (_: Exception) { result.success(false) }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "com.raha.life/privacy")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "authenticate" -> authenticate(result)
                    "secure" -> {
                        val flag = android.view.WindowManager.LayoutParams.FLAG_SECURE
                        if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "com.raha.life/cloud")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "authorizeDrive" -> authorizeDrive(call.argument<Boolean>("interactive") == true, result)
                    "pick" -> pick(result)
                    "send" -> send(call, result)
                    "check", "write", "latest", "release" -> worker.execute {
                        try {
                            val value = folder(call)
                            runOnUiThread { result.success(value) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("folder_access", null, null) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun authorizeDrive(interactive: Boolean, result: MethodChannel.Result) {
        if (driveReply != null) return result.error("busy", null, null)
        driveReply = result
        val request = AuthorizationRequest.builder()
            .setRequestedScopes(listOf(Scope("https://www.googleapis.com/auth/drive.appdata")))
            .build()
        try {
            Identity.getAuthorizationClient(this).authorize(request)
                .addOnSuccessListener { auth ->
                    if (auth.hasResolution() && interactive) {
                        try {
                            startIntentSenderForResult(requireNotNull(auth.pendingIntent).intentSender,
                                requestDrive, null, 0, 0, 0)
                        } catch (_: Exception) { finishDrive(null) }
                    } else finishDrive(auth.accessToken)
                }.addOnFailureListener { finishDrive(null) }
        } catch (_: Exception) { finishDrive(null) }
    }

    private fun finishDrive(token: String?) {
        val result = driveReply ?: return
        driveReply = null
        if (token.isNullOrBlank()) result.error("drive_authorization", null, null)
        else result.success(token)
    }

    private fun pick(reply: MethodChannel.Result) {
        if (pending != null) return reply.error("busy", null, null)
        pending = reply
        try {
            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                .addFlags(access or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PREFIX_URI_PERMISSION), requestTree)
        } catch (_: Exception) {
            pending = null
            reply.error("picker_unavailable", null, null)
        }
    }

    override fun onActivityResult(code: Int, status: Int, data: Intent?) {
        if (code == requestUnlock) {
            finishUnlock(status == Activity.RESULT_OK)
            return
        }
        if (code == requestDrive) {
            val token = try {
                if (status == Activity.RESULT_OK && data != null)
                    Identity.getAuthorizationClient(this).getAuthorizationResultFromIntent(data).accessToken
                else null
            } catch (_: Exception) { null }
            finishDrive(token)
            return
        }
        if (code != requestTree) {
            super.onActivityResult(code, status, data)
            return
        }
        val reply = pending ?: return
        pending = null
        val uri = data?.data
        if (status != Activity.RESULT_OK || uri == null) return reply.success(null)
        try {
            require(DocumentsContract.isTreeUri(uri) && uri.scheme == "content")
            require(((data?.flags ?: 0) and access) == access)
            contentResolver.takePersistableUriPermission(uri, access)
            reply.success(uri.toString())
        } catch (_: Exception) {
            reply.error("folder_access", null, null)
        }
    }

    private fun file(call: MethodCall): File {
        val name = requireNotNull(call.argument<String>("name"))
        require(pattern.matches(name))
        val root = File(cacheDir, "raha-cloud")
        root.mkdirs()
        val f = File(root, name)
        require(f.canonicalFile.parentFile == root.canonicalFile)
        return f
    }

    private fun send(call: MethodCall, reply: MethodChannel.Result) {
        try {
            val pkg = requireNotNull(apps[requireNotNull(call.argument<String>("app"))])
            val f = file(call)
            require(f.length() in 1L..maxBytes)
            val uri = FileProvider.getUriForFile(this, "$packageName.rahabackup", f)
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "application/octet-stream"
                setPackage(pkg)
                putExtra(Intent.EXTRA_STREAM, uri)
                clipData = ClipData.newUri(contentResolver, f.name, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(intent)
            reply.success(true)
        } catch (_: Exception) {
            reply.success(false)
        }
    }

    private fun folder(call: MethodCall): Any? {
        val tree = Uri.parse(requireNotNull(call.argument<String>("uri")))
        require(tree.scheme == "content" && DocumentsContract.isTreeUri(tree))
        val resolver = contentResolver
        if (call.method == "release") {
            resolver.releasePersistableUriPermission(tree, access)
            return null
        }
        require(resolver.persistedUriPermissions.any {
            it.uri == tree && it.isReadPermission && it.isWritePermission
        })
        val id = DocumentsContract.getTreeDocumentId(tree)
        val root = DocumentsContract.buildDocumentUriUsingTree(tree, id)
        if (call.method == "check") {
            return resolver.query(root, arrayOf(Document.COLUMN_FLAGS, Document.COLUMN_DISPLAY_NAME),
                null, null, null)?.use {
                require(it.moveToFirst() && (it.getInt(0) and Document.FLAG_DIR_SUPPORTS_CREATE) != 0)
                it.getString(1)?.take(60) ?: "Raha Life"
            } ?: error("No folder")
        }
        val f = file(call)
        if (call.method == "write") {
            require(f.length() in 1L..maxBytes)
            val output = requireNotNull(DocumentsContract.createDocument(
                resolver, root, "application/octet-stream", f.name))
            try {
                requireNotNull(resolver.openOutputStream(output, "w")).use { out ->
                    f.inputStream().use { require(it.copyTo(out) == f.length()) }
                }
            } catch (e: Exception) {
                try { DocumentsContract.deleteDocument(resolver, output) } catch (_: Exception) {}
                throw e
            }
            return true
        }
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id)
        var latest = ""
        var doc: Uri? = null
        requireNotNull(resolver.query(children, arrayOf(Document.COLUMN_DOCUMENT_ID,
            Document.COLUMN_DISPLAY_NAME), null, null, null)).use { rows ->
            while (rows.moveToNext()) {
                val name = rows.getString(1) ?: continue
                if (pattern.matches(name) && name > latest) {
                    latest = name
                    doc = DocumentsContract.buildDocumentUriUsingTree(tree, rows.getString(0))
                }
            }
            require(!rows.extras.getBoolean(DocumentsContract.EXTRA_LOADING, false))
        }
        val source = doc ?: return null
        require(f.createNewFile())
        requireNotNull(resolver.openInputStream(source)).use { input ->
            f.outputStream().use { out ->
                val buffer = ByteArray(64 * 1024)
                var size = 0L
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    size += count
                    require(size <= maxBytes)
                    out.write(buffer, 0, count)
                }
                require(size > 0)
            }
        }
        return latest
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }
}


// Only replenishes the notification queue. Exact delivery remains the OS alarm's job.
class ReminderRefillJob : JobService() {
    companion object {
        var ui: MethodChannel? = null
        var running: ReminderRefillJob? = null
    }
    private var engine: FlutterEngine? = null
    private var params: JobParameters? = null
    private val handler = android.os.Handler(android.os.Looper.getMainLooper())
    private val timeout = Runnable { finish(true) }

    override fun onStartJob(job: JobParameters): Boolean {
        val foreground = ui
        if (foreground != null) {
            foreground.invokeMethod("refresh", null)
            return false
        }
        running = this
        params = job
        try {
            val worker = FlutterEngine(applicationContext)
            engine = worker
            MethodChannel(worker.dartExecutor.binaryMessenger, "com.raha.life/refill")
                .setMethodCallHandler { call, result ->
                    if (call.method == "finished") {
                        result.success(null)
                        handler.post { finish(call.arguments != true) }
                    } else result.notImplemented()
                }
            val assets = io.flutter.FlutterInjector.instance().flutterLoader().findAppBundlePath()
            worker.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(assets, "refillReminders"))
            handler.postDelayed(timeout, 90000)
        } catch (_: Exception) {
            clear()
            return false
        }
        return true
    }

    fun finish(retry: Boolean) {
        val job = params ?: return
        clear()
        jobFinished(job, retry)
    }

    private fun clear() {
        handler.removeCallbacksAndMessages(null)
        params = null
        if (running === this) running = null
        engine?.destroy()
        engine = null
    }

    override fun onStopJob(job: JobParameters): Boolean {
        clear()
        return true
    }
}
