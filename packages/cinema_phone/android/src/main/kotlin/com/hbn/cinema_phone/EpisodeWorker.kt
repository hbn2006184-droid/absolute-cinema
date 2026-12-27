package com.hbn.cinema_phone

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.concurrent.futures.CallbackToFutureAdapter
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.ListenableWorker
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.google.common.util.concurrent.ListenableFuture
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit

/** Runs the app's own search for new episodes, without opening the app. */
class EpisodeWorker(context: Context, params: WorkerParameters) : ListenableWorker(context, params) {
    private var engine: FlutterEngine? = null
    private val main = Handler(Looper.getMainLooper())

    override fun startWork(): ListenableFuture<Result> = CallbackToFutureAdapter.getFuture { done ->
        main.post {
            try {
                val loader = FlutterInjector.instance().flutterLoader()
                loader.startInitialization(applicationContext)
                loader.ensureInitializationCompleteAsync(applicationContext, null, main) {
                    if (isStopped) return@ensureInitializationCompleteAsync
                    val e = FlutterEngine(applicationContext).also { engine = it }
                    MethodChannel(e.dartExecutor.binaryMessenger, "absolute_cinema/work").setMethodCallHandler { call, result ->
                        result.success(null)
                        if (call.method == "done") {
                            done.set(if (call.arguments == true) Result.success() else Result.retry())
                            main.post(::close)
                        }
                    }
                    e.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(
                        loader.findAppBundlePath(), "package:absolute_cinema/state/bells.dart", "lookForEpisodes"))
                }
            } catch (e: Exception) {
                done.set(Result.failure())
            }
        }
        "episodes"
    }

    override fun onStopped() {
        main.post(::close)
    }

    private fun close() {
        engine?.destroy()
        engine = null
    }

    companion object {
        private const val NAME = "episodes"
        private val online = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()

        fun schedule(context: Context, on: Boolean) {
            val work = WorkManager.getInstance(context)
            if (!on) {
                work.cancelUniqueWork(NAME)
                return
            }
            work.enqueueUniquePeriodicWork(NAME, ExistingPeriodicWorkPolicy.KEEP,
                PeriodicWorkRequestBuilder<EpisodeWorker>(4, TimeUnit.HOURS).setConstraints(online).build())
        }

        fun once(context: Context, after: Long) {
            WorkManager.getInstance(context).enqueueUniqueWork("$NAME-now", ExistingWorkPolicy.REPLACE,
                OneTimeWorkRequestBuilder<EpisodeWorker>().setConstraints(online).setInitialDelay(after, TimeUnit.SECONDS).build())
        }
    }
}
