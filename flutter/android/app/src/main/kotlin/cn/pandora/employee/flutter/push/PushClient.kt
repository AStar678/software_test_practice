package cn.pandora.employee.flutter.push

import java.io.BufferedReader
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URI
import java.nio.charset.StandardCharsets

/**
 * 基于 HttpURLConnection 的最小 SSE 客户端：一个实例等于一次连接尝试，不引入第三方依赖。
 *
 * 服务端保持响应不关闭，并每 15 秒发一条心跳注释；远高于该窗口的读超时就是断线探测器。
 */
internal class PushClient {
    interface Listener {
        fun onConnected()
        fun onMessage(event: PushEvent)
        fun onDisconnected(reason: String, httpStatus: Int)
    }

    @Volatile
    private var stopped = false

    @Volatile
    private var connection: HttpURLConnection? = null

    @Volatile
    private var input: InputStream? = null

    /** 中止阻塞读取；工作线程随后正常退栈。 */
    fun stop() {
        stopped = true
        val current = connection
        if (current != null) {
            try {
                current.disconnect()
            } catch (_: Exception) {
            }
        }
        val stream = input
        if (stream != null) {
            try {
                stream.close()
            } catch (_: Exception) {
            }
        }
    }

    fun run(origin: String, token: String, listener: Listener) {
        try {
            val base = URI(origin)
            val target = URI(
                base.scheme,
                base.rawAuthority,
                "/api/v1/notifications/stream",
                null,
                null,
            ).toURL()
            val conn = target.openConnection() as HttpURLConnection
            connection = conn
            conn.requestMethod = "GET"
            conn.connectTimeout = CONNECT_TIMEOUT_MS
            conn.readTimeout = READ_TIMEOUT_MS
            conn.setRequestProperty("Accept", "text/event-stream")
            conn.setRequestProperty("Cache-Control", "no-cache")
            if (token.isNotEmpty()) conn.setRequestProperty("Authorization", "Bearer $token")
            val status = conn.responseCode
            if (status != 200) {
                val body = readFully(if (status >= 400) conn.errorStream else conn.inputStream)
                val reason = if (body.isEmpty()) "HTTP $status" else "HTTP $status $body"
                listener.onDisconnected(reason, status)
                return
            }
            listener.onConnected()
            val stream = conn.inputStream
            input = stream
            readStream(stream, listener)
            listener.onDisconnected(if (stopped) "已停止" else "服务器关闭了连接", 0)
        } catch (error: Exception) {
            listener.onDisconnected(if (stopped) "已停止" else describe(error), 0)
        } finally {
            input = null
            val conn = connection
            connection = null
            if (conn != null) {
                try {
                    conn.disconnect()
                } catch (_: Exception) {
                }
            }
        }
    }

    @Throws(IOException::class)
    private fun readStream(stream: InputStream, listener: Listener) {
        val reader = BufferedReader(InputStreamReader(stream, StandardCharsets.UTF_8))
        var eventName: String? = null
        val data = StringBuilder()
        while (!stopped) {
            val line = reader.readLine() ?: break
            if (line.isEmpty()) {
                if (data.isNotEmpty()) dispatch(eventName, data.toString(), listener)
                eventName = null
                data.setLength(0)
                continue
            }
            if (line.startsWith(":")) continue // 心跳注释
            if (line.startsWith("event:")) {
                eventName = line.substring(6).trim()
            } else if (line.startsWith("data:")) {
                if (data.isNotEmpty()) data.append('\n')
                data.append(line.substring(5).trim())
            }
        }
    }

    private fun dispatch(eventName: String?, payload: String, listener: Listener) {
        if (eventName != null && eventName != "notification" && eventName != "revoked") return
        val event = PushEvent.parse(payload) ?: return
        listener.onMessage(event)
    }

    private fun describe(error: Throwable): String {
        val message = error.message
        return if (message.isNullOrBlank()) error.javaClass.simpleName else message
    }

    private fun readFully(stream: InputStream?): String {
        if (stream == null) return ""
        return try {
            stream.use { input ->
                ByteArrayOutputStream().use { output ->
                    val buffer = ByteArray(2048)
                    while (true) {
                        val count = input.read(buffer)
                        if (count == -1) break
                        output.write(buffer, 0, count)
                    }
                    val text = output.toString(StandardCharsets.UTF_8.name())
                    if (text.length > 160) text.substring(0, 160) else text
                }
            }
        } catch (_: IOException) {
            ""
        }
    }

    private companion object {
        const val CONNECT_TIMEOUT_MS = 15_000
        const val READ_TIMEOUT_MS = 75_000
    }
}
