package ing.yushu.f50pro

import android.content.Context
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URL
import java.nio.charset.StandardCharsets
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Loopback-only (127.0.0.1) HTTP/1.1 server embedded in the Android app.
 *
 * Serves the bundled 3D Web Console from assets/web/ on a same-origin localhost URL and
 * transparently reverse-proxies /ubus, LuCI endpoints (with persistent cookie jar),
 * Mihomo :9090 REST calls, and offline mobile-network subscription fetches without CORS limits.
 */
class LocalF50ProxyServer(private val appContext: Context) {
    private var serverSocket: ServerSocket? = null
    private var acceptThread: Thread? = null
    private val pool: ExecutorService = Executors.newFixedThreadPool(12)
    private val running = AtomicBoolean(false)
    private val cookieJar = ConcurrentHashMap<String, ConcurrentHashMap<String, String>>()

    @Volatile
    var port: Int = 0
        private set

    val baseUrl: String
        get() = "http://127.0.0.1:$port"

    fun start(): Int {
        if (running.get() && port > 0) return port
        val ss = ServerSocket(0, 64, InetAddress.getByName("127.0.0.1"))
        serverSocket = ss
        port = ss.localPort
        running.set(true)
        acceptThread = Thread({
            while (running.get()) {
                try {
                    val client = ss.accept()
                    pool.execute { handleClient(client) }
                } catch (_: IOException) {
                    if (!running.get()) break
                }
            }
        }, "F50LocalProxyAccept").apply {
            isDaemon = true
            start()
        }
        return port
    }

    fun stop() {
        running.set(false)
        runCatching { serverSocket?.close() }
        serverSocket = null
        pool.shutdownNow()
    }

    private fun handleClient(socket: Socket) {
        socket.use { s ->
            s.soTimeout = 20000
            val input = BufferedInputStream(s.getInputStream(), 16384)
            val output = s.getOutputStream()
            try {
                val requestLine = readLineCrlf(input) ?: return
                val parts = requestLine.trim().split(" ")
                if (parts.size < 2) {
                    writeResponse(output, 400, "text/plain; charset=utf-8", "Bad Request".toByteArray())
                    return
                }
                val method = parts[0].uppercase(Locale.US)
                val rawTarget = parts[1]

                val headers = LinkedHashMap<String, String>()
                while (true) {
                    val line = readLineCrlf(input) ?: break
                    if (line.isEmpty()) break
                    val colon = line.indexOf(':')
                    if (colon > 0) {
                        val k = line.substring(0, colon).trim().lowercase(Locale.US)
                        val v = line.substring(colon + 1).trim()
                        headers[k] = v
                    }
                }

                val body = readRequestBody(input, headers)
                val qIdx = rawTarget.indexOf('?')
                val pathOnly = if (qIdx >= 0) rawTarget.substring(0, qIdx) else rawTarget

                when {
                    method == "OPTIONS" -> {
                        writeResponse(output, 204, "text/plain", ByteArray(0))
                    }
                    rawTarget.startsWith("/__proxy__/") -> {
                        handleReverseProxy(method, rawTarget, headers, body, output)
                    }
                    pathOnly == "/__remote_fetch__" && method == "POST" -> {
                        handleRemoteFetch(body, output)
                    }
                    pathOnly == "/__check_update__" && method == "POST" -> {
                        handleCheckUpdate(body, output)
                    }
                    method == "GET" || method == "HEAD" -> {
                        handleStaticAsset(pathOnly, method == "HEAD", output)
                    }
                    else -> {
                        writeResponse(output, 404, "text/plain; charset=utf-8", "Not Found".toByteArray())
                    }
                }
            } catch (e: Exception) {
                runCatching {
                    val msg = (e.message ?: "Proxy Error").toByteArray(StandardCharsets.UTF_8)
                    writeResponse(output, 502, "text/plain; charset=utf-8", msg)
                }
            }
        }
    }

    private fun handleStaticAsset(pathOnly: String, headOnly: Boolean, output: OutputStream) {
        val cleanPath = pathOnly.removePrefix("/").ifBlank { "index.html" }
        if (cleanPath.contains("..") || cleanPath.contains("\\")) {
            writeResponse(output, 403, "text/plain; charset=utf-8", "Forbidden".toByteArray())
            return
        }
        val assetName = "web/$cleanPath"
        val bytes = try {
            appContext.assets.open(assetName).use { it.readBytes() }
        } catch (_: IOException) {
            writeResponse(output, 404, "text/plain; charset=utf-8", "Asset not found: $cleanPath".toByteArray())
            return
        }

        val finalBytes = if (cleanPath == "index.html") {
            injectAndroidScripts(String(bytes, StandardCharsets.UTF_8)).toByteArray(StandardCharsets.UTF_8)
        } else {
            bytes
        }

        val mime = when {
            cleanPath.endsWith(".html") -> "text/html; charset=utf-8"
            cleanPath.endsWith(".js") -> "application/javascript; charset=utf-8"
            cleanPath.endsWith(".json") -> "application/json; charset=utf-8"
            cleanPath.endsWith(".svg") -> "image/svg+xml"
            cleanPath.endsWith(".png") -> "image/png"
            cleanPath.endsWith(".css") -> "text/css; charset=utf-8"
            else -> "application/octet-stream"
        }
        writeResponse(output, 200, mime, if (headOnly) ByteArray(0) else finalBytes, contentLengthOverride = finalBytes.size)
    }

    private fun injectAndroidScripts(html: String): String {
        var out = html
        val preTag = "<script src=\"/android-pre.js\"></script>\n</head>"
        out = if (out.contains("</head>")) out.replaceFirst("</head>", preTag) else "<script src=\"/android-pre.js\"></script>$out"
        val postTag = "<script src=\"/android-post.js\"></script>\n</body>"
        out = if (out.contains("</body>")) out.replaceFirst("</body>", postTag) else "$out<script src=\"/android-post.js\"></script>"
        return out
    }

    private fun handleReverseProxy(
        method: String,
        rawTarget: String,
        reqHeaders: Map<String, String>,
        reqBody: ByteArray,
        output: OutputStream
    ) {
        // Format: /__proxy__/<scheme>/<hostPort>/<rest...>
        val rest = rawTarget.removePrefix("/__proxy__/")
        val s1 = rest.indexOf('/')
        if (s1 <= 0) {
            writeResponse(output, 400, "text/plain; charset=utf-8", "Invalid proxy path".toByteArray())
            return
        }
        val scheme = rest.substring(0, s1).lowercase(Locale.US)
        if (scheme != "http" && scheme != "https") {
            writeResponse(output, 400, "text/plain; charset=utf-8", "Unsupported scheme".toByteArray())
            return
        }
        val afterScheme = rest.substring(s1 + 1)
        val s2 = afterScheme.indexOf('/')
        val hostPort = if (s2 >= 0) afterScheme.substring(0, s2) else afterScheme
        val targetPath = if (s2 >= 0) afterScheme.substring(s2) else "/"

        val hostOnly = extractHostFromHostPort(hostPort).lowercase(Locale.US)
        if (isLoopbackHost(hostOnly)) {
            writeResponse(output, 403, "text/plain; charset=utf-8", "Loopback blocked".toByteArray())
            return
        }

        val targetUrl = "$scheme://$hostPort$targetPath"
        val conn = (URL(targetUrl).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 4500
            readTimeout = 16000
            useCaches = false
            instanceFollowRedirects = false
            doInput = true
        }

        try {
            reqHeaders["content-type"]?.let { conn.setRequestProperty("Content-Type", it) }
            reqHeaders["authorization"]?.let { conn.setRequestProperty("Authorization", it) }
            reqHeaders["accept"]?.let { conn.setRequestProperty("Accept", it) }
            conn.setRequestProperty("User-Agent", reqHeaders["user-agent"] ?: "F50Pro-Android/1.9.0")

            if (targetPath.startsWith("/cgi-bin/luci")) {
                val cookies = cookieJar[hostOnly]
                if (!cookies.isNullOrEmpty()) {
                    val headerVal = cookies.entries.joinToString("; ") { "${it.key}=${it.value}" }
                    conn.setRequestProperty("Cookie", headerVal)
                }
            }

            if (method == "POST" || method == "PUT" || method == "PATCH") {
                conn.doOutput = true
                conn.setFixedLengthStreamingMode(reqBody.size)
                conn.outputStream.use { it.write(reqBody) }
            }

            val rawCode = conn.responseCode
            if (rawCode == 403 && targetPath.startsWith("/cgi-bin/luci")) {
                cookieJar.remove(hostOnly)
            }
            captureSetCookies(hostOnly, conn)

            val respStream: InputStream? = if (rawCode in 200..399) conn.inputStream else conn.errorStream
            val respBytes = respStream?.use { readLimited(it, 16 * 1024 * 1024) } ?: ByteArray(0)
            val contentType = conn.contentType ?: "application/octet-stream"

            // LuCI POST /cgi-bin/luci/ returns 302 with Set-Cookie: sysauth_http=... on success.
            // Return 200 to WebView fetch() so it does not attempt a cross-origin redirect.
            val isLuciLogin = method == "POST" && (targetPath == "/cgi-bin/luci/" || targetPath == "/cgi-bin/luci")
            val outCode = if (isLuciLogin && (rawCode == 302 || rawCode == 303)) 200 else rawCode

            writeResponse(output, outCode, contentType, respBytes)
        } catch (e: Exception) {
            val errJson = JSONObject().put("error", e.message ?: "无法连接路由器 $hostPort").toString()
            writeResponse(output, 502, "application/json; charset=utf-8", errJson.toByteArray(StandardCharsets.UTF_8))
        } finally {
            conn.disconnect()
        }
    }

    private fun handleRemoteFetch(reqBody: ByteArray, output: OutputStream) {
        try {
            val req = JSONObject(String(reqBody, StandardCharsets.UTF_8))
            var curUrl = req.optString("url", "").trim()
            val ua = req.optString("ua", "clash.meta").ifBlank { "clash.meta" }
            if (!curUrl.startsWith("http://", true) && !curUrl.startsWith("https://", true)) {
                val err = JSONObject().put("ok", false).put("error", "仅支持 http:// 或 https:// 订阅地址")
                writeResponse(output, 400, "application/json; charset=utf-8", err.toString().toByteArray(StandardCharsets.UTF_8))
                return
            }

            var redirects = 0
            while (redirects < 6) {
                val u = URL(curUrl)
                if (isLoopbackHost(u.host.lowercase(Locale.US))) {
                    val err = JSONObject().put("ok", false).put("error", "禁止访问回环地址")
                    writeResponse(output, 403, "application/json; charset=utf-8", err.toString().toByteArray(StandardCharsets.UTF_8))
                    return
                }
                val conn = (u.openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 10000
                    readTimeout = 20000
                    instanceFollowRedirects = false
                    setRequestProperty("User-Agent", ua)
                    setRequestProperty("Accept", "*/*")
                }
                try {
                    val code = conn.responseCode
                    if (code in 300..399) {
                        val loc = conn.getHeaderField("Location")
                        if (!loc.isNullOrBlank()) {
                            curUrl = URL(u, loc).toString()
                            redirects++
                            continue
                        }
                    }
                    val stream = if (code in 200..399) conn.inputStream else conn.errorStream
                    val bodyBytes = stream?.use { readLimited(it, 12 * 1024 * 1024) } ?: ByteArray(0)
                    val userinfo = conn.getHeaderField("Subscription-Userinfo") ?: ""
                    val res = JSONObject()
                        .put("ok", code in 200..299)
                        .put("status", code)
                        .put("userinfo", userinfo)
                        .put("body", String(bodyBytes, StandardCharsets.UTF_8))
                    if (code !in 200..299) {
                        res.put("error", "订阅源返回 HTTP $code")
                    }
                    writeResponse(output, 200, "application/json; charset=utf-8", res.toString().toByteArray(StandardCharsets.UTF_8))
                    return
                } finally {
                    conn.disconnect()
                }
            }
            val err = JSONObject().put("ok", false).put("error", "重定向次数过多")
            writeResponse(output, 502, "application/json; charset=utf-8", err.toString().toByteArray(StandardCharsets.UTF_8))
        } catch (e: Exception) {
            val err = JSONObject().put("ok", false).put("error", e.message ?: "拉取订阅失败")
            writeResponse(output, 200, "application/json; charset=utf-8", err.toString().toByteArray(StandardCharsets.UTF_8))
        }
    }

    private fun handleCheckUpdate(reqBody: ByteArray, output: OutputStream) {
        try {
            val req = if (reqBody.isEmpty()) JSONObject() else JSONObject(String(reqBody, StandardCharsets.UTF_8))
            val mirror = req.optString("mirror", "")
            val currentVersion = req.optString("currentVersion", "1.9.0")
            val result = UpdateChecker.checkForUpdates(mirror, currentVersion)
            writeResponse(output, 200, "application/json; charset=utf-8", result.toString().toByteArray(StandardCharsets.UTF_8))
        } catch (e: Exception) {
            val err = JSONObject()
                .put("ok", false)
                .put("reachedServer", false)
                .put("offline", true)
                .put("hasUpdate", false)
                .put("error", e.message ?: "检查更新失败")
            writeResponse(output, 200, "application/json; charset=utf-8", err.toString().toByteArray(StandardCharsets.UTF_8))
        }
    }

    private fun captureSetCookies(host: String, conn: HttpURLConnection) {
        val map = cookieJar.getOrPut(host) { ConcurrentHashMap() }
        for ((k, values) in conn.headerFields) {
            if (k != null && k.equals("Set-Cookie", ignoreCase = true) && values != null) {
                for (rawCookie in values) {
                    val pair = rawCookie.substringBefore(';').trim()
                    val eq = pair.indexOf('=')
                    if (eq > 0) {
                        val name = pair.substring(0, eq).trim()
                        val value = pair.substring(eq + 1).trim()
                        if (name.isNotEmpty()) map[name] = value
                    }
                }
            }
        }
    }

    private fun extractHostFromHostPort(hostPort: String): String {
        val trimmed = hostPort.trim()
        if (trimmed.startsWith("[")) {
            val end = trimmed.indexOf(']')
            if (end > 1) return trimmed.substring(1, end)
        }
        return trimmed.substringBefore(':')
    }

    private fun isLoopbackHost(host: String): Boolean {
        val h = host.trim().lowercase(Locale.US).removePrefix("[").removeSuffix("]")
        return h.isBlank() ||
            h == "localhost" ||
            h == "127.0.0.1" ||
            h.startsWith("127.") ||
            h == "0.0.0.0" ||
            h == "::" ||
            h == "::1" ||
            h == "0:0:0:0:0:0:0:1" ||
            h.startsWith("::ffff:127.")
    }

    private fun readLineCrlf(input: InputStream): String? {
        val baos = ByteArrayOutputStream()
        var b = input.read()
        if (b == -1) return null
        while (b != -1) {
            if (b == '\n'.code) break
            if (b != '\r'.code) baos.write(b)
            if (baos.size() > 32768) break
            b = input.read()
        }
        return baos.toString("UTF-8")
    }

    private fun readRequestBody(input: InputStream, headers: Map<String, String>): ByteArray {
        val maxBytes = 16 * 1024 * 1024
        val te = headers["transfer-encoding"]?.lowercase(Locale.US) ?: ""
        if (te.contains("chunked")) {
            val out = ByteArrayOutputStream()
            while (true) {
                val sizeLine = readLineCrlf(input)?.trim() ?: break
                val sizeHex = sizeLine.substringBefore(';').trim()
                val chunkSize = sizeHex.toIntOrNull(16) ?: break
                if (chunkSize <= 0) {
                    readLineCrlf(input)
                    break
                }
                var remaining = chunkSize
                val buf = ByteArray(minOf(chunkSize, 8192))
                while (remaining > 0) {
                    val n = input.read(buf, 0, minOf(buf.size, remaining))
                    if (n <= 0) break
                    if (out.size() + n <= maxBytes) out.write(buf, 0, n)
                    remaining -= n
                }
                readLineCrlf(input)
            }
            return out.toByteArray()
        }

        val len = headers["content-length"]?.toIntOrNull()?.coerceIn(0, maxBytes) ?: 0
        if (len <= 0) return ByteArray(0)
        val data = ByteArray(len)
        var off = 0
        while (off < len) {
            val n = input.read(data, off, len - off)
            if (n <= 0) break
            off += n
        }
        return if (off == len) data else data.copyOf(off)
    }

    private fun readLimited(input: InputStream, maxBytes: Int): ByteArray {
        val out = ByteArrayOutputStream()
        val buf = ByteArray(8192)
        while (true) {
            val n = input.read(buf)
            if (n <= 0) break
            val allowed = maxBytes - out.size()
            if (allowed <= 0) break
            out.write(buf, 0, minOf(n, allowed))
        }
        return out.toByteArray()
    }

    private fun writeResponse(
        output: OutputStream,
        statusCode: Int,
        contentType: String,
        body: ByteArray,
        contentLengthOverride: Int? = null
    ) {
        val reason = when (statusCode) {
            200 -> "OK"
            204 -> "No Content"
            302 -> "Found"
            400 -> "Bad Request"
            403 -> "Forbidden"
            404 -> "Not Found"
            500 -> "Internal Server Error"
            502 -> "Bad Gateway"
            else -> "Status"
        }
        val len = contentLengthOverride ?: body.size
        val header = buildString {
            append("HTTP/1.1 ").append(statusCode).append(' ').append(reason).append("\r\n")
            append("Content-Type: ").append(contentType).append("\r\n")
            append("Content-Length: ").append(len).append("\r\n")
            append("Cache-Control: no-store\r\n")
            append("Connection: close\r\n")
            append("\r\n")
        }
        output.write(header.toByteArray(StandardCharsets.US_ASCII))
        if (body.isNotEmpty()) output.write(body)
        output.flush()
    }
}
