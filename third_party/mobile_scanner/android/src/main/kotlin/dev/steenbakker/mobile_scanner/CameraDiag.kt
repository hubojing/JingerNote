package dev.steenbakker.mobile_scanner

import android.os.SystemClock
import android.util.Log

/**
 * 相机启动链路诊断日志（本项目 fork 新增，非上游代码）。
 *
 * 背景：mobile_scanner 5.1.1 的原生 `start()` 在部分机型（Android 16 / 小米 HyperOS）
 * 上会出现「既不成功、也不报错」的静默挂起——`ProcessCameraProvider` 的 future
 * 永不完成，或底层 binder 调用卡死。此时 Dart 侧收不到任何回调，只能看到转圈，
 * 无法判断卡在哪一步。
 *
 * 做法：在启动链路的每个关键节点打点，Dart 侧通过 method channel 的
 * `diagnostics` 方法取回，直接显示在错误页上；用户长按复制即可回传，
 * 无需真机连电脑抓 logcat。
 */
object CameraDiag {
    private const val TAG = "JingerNoteCamera"
    private const val MAX_ENTRIES = 60

    private val entries = mutableListOf<String>()
    private val lock = Any()

    /** 记录一个阶段点。[detail] 用于附加异常或数量等细节。 */
    fun mark(stage: String, detail: String? = null) {
        val elapsed = SystemClock.elapsedRealtime()
        val line = if (detail.isNullOrBlank()) {
            "[${elapsed}ms] $stage"
        } else {
            "[${elapsed}ms] $stage :: $detail"
        }
        synchronized(lock) {
            entries.add(line)
            while (entries.size > MAX_ENTRIES) {
                entries.removeAt(0)
            }
        }
        Log.i(TAG, line)
    }

    /** 记录异常（取类型 + message，避免信息过长）。 */
    fun markError(stage: String, error: Throwable) {
        mark(stage, "${error.javaClass.simpleName}: ${error.message}")
    }

    /** 取回全部诊断行（供 Dart 侧显示）。 */
    fun dump(): List<String> = synchronized(lock) { entries.toList() }

    /** 清空（每次 start 前调用，避免多轮重试时日志混杂）。 */
    fun reset() = synchronized(lock) { entries.clear() }
}
