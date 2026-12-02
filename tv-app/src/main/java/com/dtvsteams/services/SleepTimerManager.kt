package com.dtvsteams.services

import android.os.Handler
import android.os.Looper
import java.util.concurrent.CopyOnWriteArrayList

enum class SleepTimerMode(val label: String, val initialSeconds: Int) {
    OFF("關閉", 0),
    MIN_15("15 分鐘", 15 * 60),
    MIN_30("30 分鐘", 30 * 60),
    MIN_45("45 分鐘", 45 * 60),
    MIN_60("60 分鐘", 60 * 60),
    END_OF_PART("播完當前分段停止", 0),
    END_OF_EPISODE("播完整集所有分段停止", 0)
}

object SleepTimerManager {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val listeners = CopyOnWriteArrayList<() -> Unit>()

    var mode: SleepTimerMode = SleepTimerMode.OFF
        private set
    var remainingSeconds: Int = 0
        private set
    var onExpired: (() -> Unit)? = null

    val isActive: Boolean
        get() = mode != SleepTimerMode.OFF

    val badgeText: String
        get() = when {
            !isActive -> ""
            mode == SleepTimerMode.END_OF_PART -> "分段"
            mode == SleepTimerMode.END_OF_EPISODE -> "整集"
            else -> "${(remainingSeconds + 59) / 60}m"
        }

    val formattedTime: String
        get() = when {
            !isActive -> ""
            mode == SleepTimerMode.END_OF_PART -> "播完當前分段後停止"
            mode == SleepTimerMode.END_OF_EPISODE -> "播完整集所有分段後停止"
            else -> "%02d:%02d".format(remainingSeconds / 60, remainingSeconds % 60)
        }

    private val tickRunnable = object : Runnable {
        override fun run() {
            if (remainingSeconds > 1) {
                remainingSeconds--
                notifyListeners()
                mainHandler.postDelayed(this, 1000L)
            } else {
                remainingSeconds = 0
                triggerExpired()
            }
        }
    }

    fun addListener(listener: () -> Unit) {
        listeners.addIfAbsent(listener)
    }

    fun removeListener(listener: () -> Unit) {
        listeners.remove(listener)
    }

    private fun notifyListeners() {
        listeners.forEach { runCatching { it() } }
    }

    fun setTimer(newMode: SleepTimerMode) {
        mainHandler.removeCallbacks(tickRunnable)
        mode = newMode
        remainingSeconds = newMode.initialSeconds
        if (remainingSeconds > 0) {
            mainHandler.postDelayed(tickRunnable, 1000L)
        }
        notifyListeners()
    }

    fun extend15Minutes() {
        mainHandler.removeCallbacks(tickRunnable)
        if (mode == SleepTimerMode.OFF || remainingSeconds <= 0) {
            mode = SleepTimerMode.MIN_15
            remainingSeconds = 15 * 60
        } else {
            remainingSeconds += 15 * 60
        }
        mainHandler.postDelayed(tickRunnable, 1000L)
        notifyListeners()
    }

    fun cancelTimer() {
        mainHandler.removeCallbacks(tickRunnable)
        mode = SleepTimerMode.OFF
        remainingSeconds = 0
        notifyListeners()
    }

    fun onPartFinished(isLastPart: Boolean) {
        if (mode == SleepTimerMode.END_OF_PART) {
            triggerExpired()
        } else if (mode == SleepTimerMode.END_OF_EPISODE && isLastPart) {
            triggerExpired()
        }
    }

    private fun triggerExpired() {
        mainHandler.removeCallbacks(tickRunnable)
        mode = SleepTimerMode.OFF
        remainingSeconds = 0
        notifyListeners()
        onExpired?.invoke()
    }
}
