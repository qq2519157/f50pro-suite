package ing.yushu.f50pro

import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.charset.StandardCharsets
import java.util.Locale

/**
 * Magpie-style unified auto-updater for F50Pro-Suite Android client.
 *
 * Features:
 *  - Mirror prefix normalization & strict shell-injection rejection (direct / https://ghfast.top/ / custom)
 *  - 3-way fault-tolerant releases/latest resolution:
 *      1) Direct GitHub API (when no mirror configured)
 *      2) Mirror-compatible github.com/<repo>/releases/latest redirect + 64KB HTML body tag extraction
 *      3) Direct GitHub API metadata fallback (still wrapping download/release URLs with mirror)
 *  - Strict SemVer comparison
 *  - Graceful pure-LAN offline & private-repo 404 handling (never throws, never stalls UI)
 */
object UpdateChecker {
    const val GITHUB_REPO = "qq2519157/f50pro-suite" // fork: own releases
    const val PRESET_MIRROR = "https://ghfast.top/"
    private val RELEASE_TAG_RE = Regex("/releases/tag/([A-Za-z0-9._-]+)")
    private val FORBIDDEN_MIRROR_RE = Regex("[\\s'\"`$;|&<>\\\\]")
    private val STRIP_TAILS = listOf(
        "https://github.com",
        "http://github.com",
        "https://raw.githubusercontent.com",
        "http://raw.githubusercontent.com"
    )

    data class MirrorValidation(val prefix: String, val error: String?)

    fun validateAndNormalizeMirror(raw: String?): MirrorValidation {
        var s = (raw ?: "").trim()
        if (s.isEmpty()) return MirrorValidation("", null)
        if (FORBIDDEN_MIRROR_RE.containsMatchIn(s)) {
            return MirrorValidation("", "镜像地址不能包含空格或 Shell 特殊字符（如 ; | & $ ` 引号）")
        }
        if (!s.startsWith("http://", ignoreCase = true) && !s.startsWith("https://", ignoreCase = true)) {
            s = "https://$s"
        }
        val lower = s.lowercase(Locale.US)
        for (tail in STRIP_TAILS) {
            val idx = lower.indexOf(tail)
            if (idx > 0) {
                s = s.substring(0, idx)
                break
            }
        }
        if (!s.endsWith("/")) s += "/"
        return try {
            val u = URL(s)
            val scheme = u.protocol.lowercase(Locale.US)
            if (scheme != "http" && scheme != "https") {
                return MirrorValidation("", "镜像前缀仅支持 http:// 或 https://")
            }
            val host = u.host.lowercase(Locale.US)
            if (host.isBlank() || (!host.contains(".") && host != "localhost" && !host.contains(":"))) {
                return MirrorValidation("", "镜像前缀格式无效，示例：https://ghfast.top/")
            }
            if (host == "github.com" || host == "raw.githubusercontent.com") {
                return MirrorValidation("", "直连 GitHub 请直接留空，无需填写 github.com")
            }
            MirrorValidation(s, null)
        } catch (_: Exception) {
            MirrorValidation("", "镜像前缀格式无效，示例：https://ghfast.top/")
        }
    }

    fun wrapGitHubUrl(url: String, mirrorPrefix: String): String {
        val clean = url.trim()
        val prefix = mirrorPrefix.trim()
        if (prefix.isEmpty()) return clean
        val lower = clean.lowercase(Locale.US)
        if (lower.startsWith("https://github.com/") || lower.startsWith("https://raw.githubusercontent.com/")) {
            return prefix + clean
        }
        return clean
    }

    fun extractReleaseTag(text: String?): String? {
        if (text.isNullOrEmpty()) return null
        return RELEASE_TAG_RE.find(text)?.groupValues?.getOrNull(1)
    }

    fun parseSemVer(version: String?): List<Int>? {
        var s = (version ?: "").trim()
        if (s.isEmpty()) return null
        if (s.startsWith("v") || s.startsWith("V")) s = s.substring(1)
        s = s.substringBefore('-').substringBefore('+').trim()
        if (s.isEmpty()) return null
        val parts = s.split('.')
        val out = ArrayList<Int>(parts.size)
        for (p in parts) {
            if (p.isEmpty() || !p.all { it.isDigit() }) return null
            out.add(p.toIntOrNull() ?: return null)
        }
        return out
    }

    fun isVersionNewer(candidate: String?, current: String?): Boolean {
        val ca = parseSemVer(candidate) ?: return false
        val cu = parseSemVer(current) ?: return false
        val maxLen = maxOf(ca.size, cu.size)
        for (i in 0 until maxLen) {
            val a = if (i < ca.size) ca[i] else 0
            val b = if (i < cu.size) cu[i] else 0
            if (a != b) return a > b
        }
        return false
    }

    fun checkForUpdates(mirrorRaw: String?, currentVersion: String): JSONObject {
        val curVer = currentVersion.trim().ifEmpty { "1.9.0" }
        val validation = validateAndNormalizeMirror(mirrorRaw)
        if (validation.error != null) {
            return JSONObject()
                .put("ok", false)
                .put("reachedServer", false)
                .put("offline", false)
                .put("hasUpdate", false)
                .put("currentVersion", curVer)
                .put("latestTag", "")
                .put("downloadUrl", "")
                .put("releaseUrl", "")
                .put("apkUrl", "")
                .put("mirrorPrefix", "")
                .put("pathUsed", "validation")
                .put("error", validation.error)
        }

        val mirrorPrefix = validation.prefix
        val apiUrl = "https://api.github.com/repos/$GITHUB_REPO/releases/latest"
        var latestTag = ""
        var downloadUrl = ""
        var releaseUrl = ""
        var reachedServer = false
        var pathUsed = ""

        // Path 1: Direct GitHub API (only when no mirror configured)
        if (mirrorPrefix.isEmpty()) {
            val apiRes = fetchGitHubApiRelease(apiUrl, "", 6500)
            if (apiRes.reachedServer) reachedServer = true
            if (apiRes.tag.isNotEmpty()) {
                latestTag = apiRes.tag
                downloadUrl = apiRes.downloadUrl
                releaseUrl = apiRes.releaseUrl
                pathUsed = "api"
            } else if (apiRes.statusCode == 404) {
                pathUsed = "api-404"
            }
        }

        // Path 2: Mirror-compatible releases/latest redirect URL + 64KB HTML body extraction
        if (latestTag.isEmpty() && !reachedServer) {
            val latestUrl = "${mirrorPrefix}https://github.com/$GITHUB_REPO/releases/latest"
            val probe = probeMirrorLatest(latestUrl, mirrorPrefix, 7500)
            if (probe.reachedServer) reachedServer = true
            if (probe.tag.isNotEmpty()) {
                latestTag = probe.tag
                releaseUrl = wrapGitHubUrl("https://github.com/$GITHUB_REPO/releases/tag/$latestTag", mirrorPrefix)
                downloadUrl = wrapGitHubUrl(
                    "https://github.com/$GITHUB_REPO/releases/download/$latestTag/F50Pro-Android-$latestTag.apk",
                    mirrorPrefix
                )
                pathUsed = "mirror-latest"
            } else if (probe.statusCode == 404) {
                pathUsed = "mirror-404"
            }
        }

        // Path 3: Direct GitHub API metadata fallback (downloads & release URLs STILL wrapped with mirrorPrefix)
        if (latestTag.isEmpty() && mirrorPrefix.isNotEmpty()) {
            val apiRes = fetchGitHubApiRelease(apiUrl, mirrorPrefix, 5500)
            if (apiRes.reachedServer) reachedServer = true
            if (apiRes.tag.isNotEmpty()) {
                latestTag = apiRes.tag
                downloadUrl = apiRes.downloadUrl
                releaseUrl = apiRes.releaseUrl
                pathUsed = "api-fallback"
            } else if (apiRes.statusCode == 404) {
                pathUsed = "api-fallback-404"
            }
        }

        val releasesIndex = wrapGitHubUrl("https://github.com/$GITHUB_REPO/releases", mirrorPrefix)
        if (latestTag.isEmpty()) {
            return if (reachedServer) {
                JSONObject()
                    .put("ok", true)
                    .put("reachedServer", true)
                    .put("offline", false)
                    .put("hasUpdate", false)
                    .put("currentVersion", curVer)
                    .put("latestTag", "")
                    .put("downloadUrl", "")
                    .put("releaseUrl", releasesIndex)
                    .put("apkUrl", "")
                    .put("mirrorPrefix", mirrorPrefix)
                    .put("pathUsed", pathUsed.ifEmpty { "no-release" })
                    .put("error", JSONObject.NULL)
            } else {
                JSONObject()
                    .put("ok", false)
                    .put("reachedServer", false)
                    .put("offline", true)
                    .put("hasUpdate", false)
                    .put("currentVersion", curVer)
                    .put("latestTag", "")
                    .put("downloadUrl", "")
                    .put("releaseUrl", releasesIndex)
                    .put("apkUrl", "")
                    .put("mirrorPrefix", mirrorPrefix)
                    .put("pathUsed", "offline")
                    .put("error", "当前无外网连接（如纯局域网直连 F50 Pro）或镜像响应超时")
            }
        }

        val hasUpdate = isVersionNewer(latestTag, curVer)
        val finalRelease = releaseUrl.ifEmpty {
            wrapGitHubUrl("https://github.com/$GITHUB_REPO/releases/tag/$latestTag", mirrorPrefix)
        }
        val finalDownload = downloadUrl.ifEmpty { finalRelease }
        return JSONObject()
            .put("ok", true)
            .put("reachedServer", true)
            .put("offline", false)
            .put("hasUpdate", hasUpdate)
            .put("currentVersion", curVer)
            .put("latestTag", latestTag)
            .put("downloadUrl", finalDownload)
            .put("apkUrl", finalDownload)
            .put("releaseUrl", finalRelease)
            .put("mirrorPrefix", mirrorPrefix)
            .put("pathUsed", pathUsed)
            .put("error", JSONObject.NULL)
    }

    private data class ProbeOutcome(
        val reachedServer: Boolean = false,
        val statusCode: Int = 0,
        val tag: String = "",
        val downloadUrl: String = "",
        val releaseUrl: String = ""
    )

    private fun fetchGitHubApiRelease(apiUrl: String, mirrorPrefix: String, timeoutMs: Int): ProbeOutcome {
        return try {
            val conn = (URL(apiUrl).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = timeoutMs
                readTimeout = timeoutMs
                useCaches = false
                instanceFollowRedirects = true
                setRequestProperty("Accept", "application/vnd.github+json")
                setRequestProperty("User-Agent", "F50Pro-Android/1.9.0")
            }
            try {
                val code = conn.responseCode
                if (code == 404) return ProbeOutcome(reachedServer = true, statusCode = 404)
                if (code !in 200..299) return ProbeOutcome(reachedServer = false, statusCode = code)
                val body = conn.inputStream.use { readLimitedString(it, 512 * 1024) }
                val json = JSONObject(body)
                val tag = json.optString("tag_name", "").trim()
                val htmlUrl = json.optString("html_url", "").trim()
                    .ifEmpty { if (tag.isNotEmpty()) "https://github.com/$GITHUB_REPO/releases/tag/$tag" else "" }
                val apkUrl = pickApkAssetUrl(json.optJSONArray("assets"))
                val wrappedRelease = wrapGitHubUrl(htmlUrl, mirrorPrefix)
                val wrappedDownload = wrapGitHubUrl(apkUrl.ifEmpty { htmlUrl }, mirrorPrefix)
                ProbeOutcome(
                    reachedServer = true,
                    statusCode = code,
                    tag = tag,
                    downloadUrl = wrappedDownload,
                    releaseUrl = wrappedRelease
                )
            } finally {
                conn.disconnect()
            }
        } catch (_: Exception) {
            ProbeOutcome()
        }
    }

    private fun pickApkAssetUrl(assets: JSONArray?): String {
        if (assets == null) return ""
        for (i in 0 until assets.length()) {
            val item = assets.optJSONObject(i) ?: continue
            val name = item.optString("name", "")
            val url = item.optString("browser_download_url", "")
            if (url.isNotEmpty() && (name.endsWith(".apk", ignoreCase = true) || url.endsWith(".apk", ignoreCase = true))) {
                return url
            }
        }
        return ""
    }

    private fun probeMirrorLatest(startUrl: String, mirrorPrefix: String, timeoutMs: Int): ProbeOutcome {
        return try {
            var curUrl = startUrl
            var redirects = 0
            while (redirects < 6) {
                val u = URL(curUrl)
                val hostLower = u.host.lowercase(Locale.US)
                if (isLoopbackHost(hostLower)) return ProbeOutcome()
                val conn = (u.openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = timeoutMs
                    readTimeout = timeoutMs
                    useCaches = false
                    instanceFollowRedirects = false
                    setRequestProperty("User-Agent", "F50Pro-Android/1.9.0")
                    setRequestProperty("Accept", "text/html,application/xhtml+xml")
                }
                try {
                    val code = conn.responseCode
                    if (code == 404) return ProbeOutcome(reachedServer = true, statusCode = 404)
                    if (code in 300..399) {
                        val loc = conn.getHeaderField("Location")
                        if (!loc.isNullOrBlank()) {
                            val nextUrl = URL(u, loc).toString()
                            val locTag = extractReleaseTag(nextUrl)
                            if (!locTag.isNullOrEmpty()) {
                                return ProbeOutcome(reachedServer = true, statusCode = code, tag = locTag)
                            }
                            curUrl = nextUrl
                            redirects++
                            continue
                        }
                    }
                    if (code in 200..399) {
                        val urlTag = extractReleaseTag(curUrl)
                        if (!urlTag.isNullOrEmpty()) {
                            return ProbeOutcome(reachedServer = true, statusCode = code, tag = urlTag)
                        }
                        val snippet = conn.inputStream?.use { readLimitedString(it, 65536) } ?: ""
                        val bodyTag = extractReleaseTag(snippet) ?: ""
                        return ProbeOutcome(reachedServer = true, statusCode = code, tag = bodyTag)
                    }
                    return ProbeOutcome(reachedServer = false, statusCode = code)
                } finally {
                    conn.disconnect()
                }
            }
            ProbeOutcome()
        } catch (_: Exception) {
            ProbeOutcome()
        }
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

    private fun readLimitedString(input: InputStream, maxBytes: Int): String {
        val out = ByteArrayOutputStream()
        val buf = ByteArray(4096)
        while (true) {
            val n = input.read(buf)
            if (n <= 0) break
            val allowed = maxBytes - out.size()
            if (allowed <= 0) break
            out.write(buf, 0, minOf(n, allowed))
        }
        return String(out.toByteArray(), StandardCharsets.UTF_8)
    }
}
