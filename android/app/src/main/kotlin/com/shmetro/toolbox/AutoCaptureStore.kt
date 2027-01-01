package com.shmetro.toolbox

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.RandomAccessFile
import java.nio.charset.StandardCharsets

/**
 * 跨进程安全的极简本地存储（供主 Flutter 进程与独立的 `:capture` 通知监听进程共享）。
 * 不使用跨进程不安全的 SharedPreferences，直接通过 FileChannel 排他锁读写极小文件。
 */
internal object AutoCaptureStore {
    private const val DIR_NAME = "ShanghaiMetroFare"
    private const val FLAG_FILE = "auto_record_enabled.flag"
    private const val QUEUE_FILE = "auto_capture_queue.jsonl"
    private const val DIAG_FILE = "auto_capture_diag.jsonl"
    private const val LOCK_FILE = "auto_capture.lock"
    private const val MAX_QUEUE = 120
    private const val MAX_DIAG = 16

    private fun dir(context: Context): File {
        val d = File(context.filesDir, DIR_NAME)
        if (!d.exists()) d.mkdirs()
        return d
    }

    private inline fun <T> withLock(context: Context, block: (File) -> T): T {
        val d = dir(context)
        val lockFile = File(d, LOCK_FILE)
        return RandomAccessFile(lockFile, "rw").use { raf ->
            raf.channel.lock().use {
                block(d)
            }
        }
    }

    fun isEnabled(context: Context): Boolean {
        return try {
            val f = File(dir(context), FLAG_FILE)
            f.exists() && f.readText(StandardCharsets.UTF_8).trim() == "1"
        } catch (_: Throwable) {
            false
        }
    }

    fun setEnabled(context: Context, enabled: Boolean) {
        try {
            withLock(context) { d ->
                File(d, FLAG_FILE).writeText(if (enabled) "1" else "0", StandardCharsets.UTF_8)
            }
        } catch (_: Throwable) {
        }
    }

    fun appendCaptured(context: Context, timestamp: Long, pkg: String, text: String, addToQueue: Boolean = true) {
        val clean = text.replace(Regex("\\s+"), " ").trim().take(480)
        if (clean.isEmpty()) return
        val obj = JSONObject().apply {
            put("ts", timestamp)
            put("pkg", pkg)
            put("text", clean)
        }.toString()
        try {
            withLock(context) { d ->
                if (addToQueue) {
                    appendBoundedLine(File(d, QUEUE_FILE), obj, MAX_QUEUE)
                }
                appendBoundedLine(File(d, DIAG_FILE), obj, MAX_DIAG)
            }
        } catch (_: Throwable) {
        }
    }

    fun drainQueue(context: Context): List<Map<String, Any>> {
        return try {
            withLock(context) { d ->
                val f = File(d, QUEUE_FILE)
                if (!f.exists()) return@withLock emptyList()
                val items = readLinesAsMaps(f)
                f.writeText("", StandardCharsets.UTF_8)
                items
            }
        } catch (_: Throwable) {
            emptyList()
        }
    }

    fun readDiag(context: Context): List<Map<String, Any>> {
        return try {
            withLock(context) { d ->
                val f = File(d, DIAG_FILE)
                if (!f.exists()) return@withLock emptyList()
                readLinesAsMaps(f).reversed()
            }
        } catch (_: Throwable) {
            emptyList()
        }
    }

    fun clearDiag(context: Context) {
        try {
            withLock(context) { d ->
                val f = File(d, DIAG_FILE)
                if (f.exists()) f.writeText("", StandardCharsets.UTF_8)
            }
        } catch (_: Throwable) {
        }
    }

    private fun appendBoundedLine(file: File, jsonLine: String, maxLines: Int) {
        val lines = if (file.exists()) {
            file.readLines(StandardCharsets.UTF_8).filter { it.isNotBlank() }.toMutableList()
        } else {
            mutableListOf()
        }
        lines.add(jsonLine)
        val trimmed = if (lines.size > maxLines) lines.subList(lines.size - maxLines, lines.size) else lines
        file.writeText(trimmed.joinToString("\n") + "\n", StandardCharsets.UTF_8)
    }

    private fun readLinesAsMaps(file: File): List<Map<String, Any>> {
        val out = mutableListOf<Map<String, Any>>()
        for (line in file.readLines(StandardCharsets.UTF_8)) {
            val s = line.trim()
            if (s.isEmpty()) continue
            try {
                val j = JSONObject(s)
                out.add(
                    mapOf(
                        "ts" to j.optLong("ts", System.currentTimeMillis()),
                        "pkg" to j.optString("pkg", ""),
                        "text" to j.optString("text", ""),
                    )
                )
            } catch (_: Throwable) {
            }
        }
        return out
    }

    /**
     * 递归提取澎湃 OS 焦点通知（`miui.focus.param` JSON）中的人类可读文本字段，
     * 跳过图标键名（miui.focus.pic_*）、十六进制颜色码与纯数字/布尔值。
     */
    fun extractHyperOsFocusTexts(rawJson: String): List<String> {
        val result = LinkedHashSet<String>()
        fun visit(node: Any?) {
            when (node) {
                is JSONObject -> {
                    val keys = node.keys()
                    while (keys.hasNext()) {
                        val k = keys.next()
                        if (k.contains("pic", ignoreCase = true) ||
                            k.contains("color", ignoreCase = true) ||
                            k.contains("action", ignoreCase = true) ||
                            k == "business" || k == "protocol" || k == "type"
                        ) {
                            continue
                        }
                        visit(node.opt(k))
                    }
                }
                is JSONArray -> {
                    for (i in 0 until node.length()) {
                        visit(node.opt(i))
                    }
                }
                is String -> {
                    val s = node.trim()
                    if (s.length in 2..160 &&
                        !s.startsWith("#") &&
                        !s.startsWith("http") &&
                        !s.startsWith("miui.focus.") &&
                        !s.matches(Regex("^[0-9a-zA-Z_.-]+$"))
                    ) {
                        result.add(s)
                    }
                }
            }
        }
        try {
            visit(JSONObject(rawJson))
        } catch (_: Throwable) {
        }
        return result.toList()
    }
}
