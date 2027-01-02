package com.shmetro.toolbox

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.RandomAccessFile
import java.nio.charset.StandardCharsets

/**
 * 跨进程安全的极简本地存储（供主 Flutter 进程与独立的 `:capture` 通知/被动定位进程共享）。
 * 通过 FileChannel 排他锁原子读写极小 JSON 文件，零 IPC 负担、零跨进程 SharedPreferences 竞态。
 */
internal object AutoCaptureStore {
    private const val DIR_NAME = "ShanghaiMetroFare"
    private const val CONFIG_FILE = "auto_record_config.json"
    private const val QUEUE_FILE = "auto_capture_queue.jsonl"
    private const val DIAG_FILE = "auto_capture_diag.jsonl"
    private const val LOCK_FILE = "auto_capture.lock"
    private const val MAX_QUEUE = 160
    private const val MAX_DIAG = 20

    data class NativeConfig(
        val enabled: Boolean = false,
        val locationAssist: Boolean = true,
        val passiveLocation: Boolean = false,
    )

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

    fun readConfig(context: Context): NativeConfig {
        return try {
            val f = File(dir(context), CONFIG_FILE)
            if (!f.exists()) return NativeConfig()
            val j = JSONObject(f.readText(StandardCharsets.UTF_8))
            NativeConfig(
                enabled = j.optBoolean("enabled", false),
                locationAssist = j.optBoolean("locationAssist", true),
                passiveLocation = j.optBoolean("passiveLocation", false),
            )
        } catch (_: Throwable) {
            NativeConfig()
        }
    }

    fun writeConfig(context: Context, cfg: NativeConfig) {
        try {
            val body = JSONObject().apply {
                put("enabled", cfg.enabled)
                put("locationAssist", cfg.locationAssist)
                put("passiveLocation", cfg.passiveLocation)
            }.toString()
            withLock(context) { d ->
                File(d, CONFIG_FILE).writeText(body, StandardCharsets.UTF_8)
            }
        } catch (_: Throwable) {
        }
    }

    fun isEnabled(context: Context): Boolean = readConfig(context).enabled

    fun appendCaptured(
        context: Context,
        timestamp: Long,
        pkg: String,
        text: String,
        lat: Double? = null,
        lon: Double? = null,
        acc: Float? = null,
        kind: String = "notif",
        addToQueue: Boolean = true,
        addToDiag: Boolean = true,
    ) {
        val clean = text.replace(Regex("\\s+"), " ").trim().take(480)
        if (clean.isEmpty() && kind != "loc") return
        val obj = JSONObject().apply {
            put("ts", timestamp)
            put("pkg", pkg)
            put("text", clean)
            put("kind", kind)
            if (lat != null && lon != null) {
                put("lat", lat)
                put("lon", lon)
                if (acc != null) put("acc", acc.toDouble())
            }
        }.toString()
        try {
            withLock(context) { d ->
                if (addToQueue) appendBoundedLine(File(d, QUEUE_FILE), obj, MAX_QUEUE)
                if (addToDiag) appendBoundedLine(File(d, DIAG_FILE), obj, MAX_DIAG)
            }
        } catch (_: Throwable) {
        }
    }

    // Keep the batch until Flutter has atomically saved both the ledger and the receipt.
    // Later taps append to a fresh queue, so acknowledging this batch cannot erase them.
    fun readBatch(context: Context): Map<String, Any>? {
        return try {
            withLock(context) { d ->
                val existing = d.listFiles()?.firstOrNull {
                    it.name.startsWith("pending_capture_") && it.name.endsWith(".jsonl")
                }
                val file = existing ?: run {
                    val queue = File(d, QUEUE_FILE)
                    if (queue.length() == 0L) return@withLock null
                    val next = File(d, "pending_capture_${java.util.UUID.randomUUID()}.jsonl")
                    if (!queue.renameTo(next)) return@withLock null
                    next
                }
                mapOf("id" to file.name, "events" to readLinesAsMaps(file))
            }
        } catch (_: Exception) {
            null
        }
    }

    fun acknowledgeBatch(context: Context, id: String): Boolean {
        if (!id.startsWith("pending_capture_") || !id.endsWith(".jsonl")) return false
        return try {
            withLock(context) { d ->
                d.listFiles()?.firstOrNull { it.name == id }?.delete() == true
            }
        } catch (_: Exception) {
            false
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
        val tmp = File(file.parentFile, file.name + ".tmp")
        tmp.writeText(trimmed.joinToString("\n") + "\n", StandardCharsets.UTF_8)
        if (!tmp.renameTo(file)) tmp.delete()
    }

    private fun readLinesAsMaps(file: File): List<Map<String, Any>> {
        val out = mutableListOf<Map<String, Any>>()
        for (line in file.readLines(StandardCharsets.UTF_8)) {
            val s = line.trim()
            if (s.isEmpty()) continue
            try {
                val j = JSONObject(s)
                val map = mutableMapOf<String, Any>(
                    "ts" to j.optLong("ts", System.currentTimeMillis()),
                    "pkg" to j.optString("pkg", ""),
                    "text" to j.optString("text", ""),
                    "kind" to j.optString("kind", "notif"),
                )
                if (j.has("lat") && j.has("lon")) {
                    map["lat"] = j.optDouble("lat")
                    map["lon"] = j.optDouble("lon")
                    if (j.has("acc")) map["acc"] = j.optDouble("acc")
                }
                out.add(map)
            } catch (_: Throwable) {
            }
        }
        return out
    }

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
                    for (i in 0 until node.length()) visit(node.opt(i))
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
