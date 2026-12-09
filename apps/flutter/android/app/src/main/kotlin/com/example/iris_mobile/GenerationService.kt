package com.example.iris_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.ResultReceiver
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Keeps the existing Flutter engine runnable; never starts or replays a request. */
class GenerationService : Service() {
    private var cpuLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        @Suppress("DEPRECATION")
        val reply = intent?.getParcelableExtra<ResultReceiver>(REPLY)
        try {
            startForeground(NOTIFICATION, notification())
            if (cpuLock == null) {
                val power = getSystemService(PowerManager::class.java)
                cpuLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:images").apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
            reply?.send(RESULT_READY, null)
        } catch (_: RuntimeException) {
            reply?.send(RESULT_UNAVAILABLE, null)
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        stopSelf()
    }

    override fun onDestroy() {
        cpuLock?.let { if (it.isHeld) it.release() }
        cpuLock = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    private fun notification(): Notification {
        val name = getString(R.string.generation_notification_title)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, name, NotificationManager.IMPORTANCE_LOW)
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val openApp = packageManager.getLaunchIntentForPackage(packageName)?.let { launch ->
            PendingIntent.getActivity(this, 0, launch, PendingIntent.FLAG_IMMUTABLE)
        }
        return builder.setSmallIcon(R.drawable.ic_iris_mono)
            .setContentTitle(name)
            .setContentText(getString(R.string.generation_notification_body))
            .setContentIntent(openApp)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .build()
    }

    companion object {
        private const val CHANNEL = "generation"
        private const val NOTIFICATION = 1
        private const val REPLY = "reply"
        private const val RESULT_READY = 1
        private const val RESULT_UNAVAILABLE = 0

        fun connect(context: Context, messenger: BinaryMessenger): MethodChannel =
            MethodChannel(messenger, "iris/generation").also { channel ->
                channel.setMethodCallHandler { call, result ->
                    val service = Intent(context, GenerationService::class.java)
                    when (call.method) {
                        "start" -> {
                            val reply = object : ResultReceiver(Handler(Looper.getMainLooper())) {
                                override fun onReceiveResult(code: Int, data: android.os.Bundle?) {
                                    if (code == RESULT_READY) result.success(null)
                                    else result.error("backgroundUnavailable", null, null)
                                }
                            }
                            service.putExtra(REPLY, reply)
                            try {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    context.startForegroundService(service)
                                } else {
                                    context.startService(service)
                                }
                            } catch (_: RuntimeException) {
                                result.error("backgroundUnavailable", null, null)
                            }
                        }
                        "stop" -> {
                            stop(context)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                }
            }

        fun stop(context: Context) {
            context.stopService(Intent(context, GenerationService::class.java))
        }
    }
}
