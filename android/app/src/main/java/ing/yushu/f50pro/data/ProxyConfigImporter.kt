package ing.yushu.f50pro.data

import android.net.Uri
import android.util.Base64
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLDecoder

sealed class ImportedConfigKind {
    data class ClashYaml(val yaml: String, val nodeCountHint: Int) : ImportedConfigKind()
    data class SubscriptionUrl(val url: String, val sourceApp: String) : ImportedConfigKind()
    data class ParsedNodes(val nodes: List<ConvertedNode>, val sourceLabel: String) : ImportedConfigKind()

    val summaryTitle: String
        get() = when (this) {
            is ClashYaml -> if (nodeCountHint > 0) "Clash / Mihomo 完整配置（约 $nodeCountHint 个节点）" else "Clash / Mihomo 完整配置"
            is SubscriptionUrl -> "${sourceApp}订阅链接"
            is ParsedNodes -> "$sourceLabel（识别到 ${nodes.size} 个节点）"
        }
}

data class ConvertedNode(
    val name: String,
    val type: String,
    val server: String,
    val port: Int,
    val yamlBlock: String
)

object ProxyConfigImporter {

    fun inspect(rawInput: String): ImportedConfigKind {
        val trimmed = rawInput.trim()
        require(trimmed.isNotEmpty()) { "未检测到可导入内容，请先复制小火箭/Clash 订阅或节点链接" }

        unwrapDeepLink(trimmed)?.let { return it }

        if (!trimmed.contains("\n") && (trimmed.startsWith("https://") || trimmed.startsWith("http://"))) {
            return ImportedConfigKind.SubscriptionUrl(trimmed, "通用机场")
        }

        if (looksLikeClashYaml(trimmed)) {
            return ImportedConfigKind.ClashYaml(trimmed, countYamlProxies(trimmed))
        }

        val uriNodes = parseShareUrisOrBase64(trimmed)
        if (uriNodes.isNotEmpty()) {
            return ImportedConfigKind.ParsedNodes(dedupe(uriNodes), "小火箭 / 通用节点")
        }

        val confNodes = parseConf(trimmed)
        if (confNodes.isNotEmpty()) {
            return ImportedConfigKind.ParsedNodes(dedupe(confNodes), "小火箭 / Surge .conf")
        }

        throw IllegalArgumentException("未能识别格式。支持：订阅链接、Clash YAML、小火箭节点(ss/vmess/vless/trojan/hy2/tuic)、Base64 或 .conf")
    }

    suspend fun fetchAndConvertSubscription(urlStr: String): Triple<String, String, Boolean> = withContext(Dispatchers.IO) {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 15000
            readTimeout = 18000
            setRequestProperty("User-Agent", "clash.meta")
        }
        val code = conn.responseCode
        val text = (if (code in 200..299) conn.inputStream else conn.errorStream)
            ?.bufferedReader()?.readText()?.trim().orEmpty()
        conn.disconnect()

        if (code !in 200..299 || text.isEmpty()) {
            throw IllegalStateException("拉取订阅失败 (HTTP $code)")
        }

        if (looksLikeClashYaml(text)) {
            return@withContext Triple(text, "已拉取原生 Clash/Mihomo 配置（约 ${countYamlProxies(text)} 个节点）", true)
        }
        val nodes = dedupe(parseShareUrisOrBase64(text))
        if (nodes.isNotEmpty()) {
            return@withContext Triple(buildMihomoYaml(nodes, "自动转换订阅"), "已自动转换为 Mihomo 配置（${nodes.size} 个节点）", false)
        }
        val confNodes = dedupe(parseConf(text))
        if (confNodes.isNotEmpty()) {
            return@withContext Triple(buildMihomoYaml(confNodes, "自动转换 .conf"), "已自动转换 .conf（${confNodes.size} 个节点）", false)
        }
        throw IllegalArgumentException("订阅返回内容无法解析为节点或 Clash 配置")
    }

    fun buildMihomoYaml(nodes: List<ConvertedNode>, title: String = "F50Pro 导入配置"): String {
        val clean = dedupe(nodes)
        val quoted = clean.joinToString("\n") { "      - ${yamlQuote(it.name)}" }
        val blocks = clean.joinToString("\n") { it.yamlBlock }
        return """
            # $title - Generated locally by F50 Pro Android App
            mixed-port: 7893
            allow-lan: true
            bind-address: '*'
            mode: rule
            log-level: warning
            ipv6: false
            external-controller: 0.0.0.0:9090
            external-ui: ui

            profile:
              store-selected: true
              store-fake-ip: false

            dns:
              enable: true
              listen: 0.0.0.0:7874
              ipv6: false
              enhanced-mode: fake-ip
              fake-ip-range: 198.18.0.1/16
              default-nameserver:
                - 223.5.5.5
                - 119.29.29.29
              proxy-server-nameserver:
                - 223.5.5.5
                - 119.29.29.29
                - https://dns.alidns.com/dns-query
                - https://doh.pub/dns-query
              respect-rules: true
              nameserver:
                - https://doh.pub/dns-query
                - https://dns.alidns.com/dns-query

            proxies:
            $blocks

            proxy-groups:
              - name: "🚀 节点选择"
                type: select
                proxies:
                  - "♻️ 自动测速"
            $quoted
                  - DIRECT

              - name: "♻️ 自动测速"
                type: url-test
                url: http://www.gstatic.com/generate_204
                interval: 300
                tolerance: 60
                proxies:
            $quoted

            rules:
              - GEOIP,PRIVATE,DIRECT,no-resolve
              - GEOSITE,cn,DIRECT
              - GEOIP,CN,DIRECT,no-resolve
              - MATCH,🚀 节点选择
        """.trimIndent()
    }

    private fun unwrapDeepLink(text: String): ImportedConfigKind? {
        val lower = text.lowercase()
        if (lower.startsWith("shadowrocket://add/")) {
            val rest = text.substring("shadowrocket://add/".length)
            if (rest.lowercase().startsWith("sub://")) {
                decodeSub(rest)?.let { return ImportedConfigKind.SubscriptionUrl(it, "小火箭 (Shadowrocket)") }
            }
            val nodes = parseShareUrisOrBase64(rest)
            if (nodes.isNotEmpty()) return ImportedConfigKind.ParsedNodes(dedupe(nodes), "小火箭节点")
        }
        if (lower.startsWith("sub://")) {
            decodeSub(text)?.let { return ImportedConfigKind.SubscriptionUrl(it, "小火箭 (Shadowrocket)") }
        }
        if (lower.startsWith("clash://") || lower.startsWith("stash://") || lower.startsWith("mihomo://") || lower.startsWith("loon://")) {
            val u = Uri.parse(text).getQueryParameter("url")
            if (!u.isNullOrBlank()) {
                val app = when {
                    lower.startsWith("stash://") -> "Stash"
                    lower.startsWith("loon://") -> "Loon"
                    else -> "Clash"
                }
                return ImportedConfigKind.SubscriptionUrl(u, app)
            }
        }
        return null
    }

    private fun decodeSub(raw: String): String? {
        val b64 = raw.substring("sub://".length).substringBefore('#').substringBefore('?')
        val decoded = decodeB64(b64)?.trim() ?: return null
        return if (decoded.startsWith("http://") || decoded.startsWith("https://")) decoded else null
    }

    private fun looksLikeClashYaml(text: String): Boolean {
        val lines = text.lineSequence().take(120).map { it.trim() }.toList()
        val hasProxies = lines.any { it.startsWith("proxies:") || it.startsWith("proxy-providers:") }
        val hasRest = lines.any { it.startsWith("proxy-groups:") || it.startsWith("rules:") || it.startsWith("mixed-port:") || it.startsWith("port:") }
        return hasProxies && hasRest
    }

    private fun countYamlProxies(text: String): Int {
        var inProxies = false
        var count = 0
        for (line in text.lineSequence()) {
            if (line.startsWith("proxies:")) { inProxies = true; continue }
            if (inProxies) {
                if (line.isNotEmpty() && !line.startsWith(" ") && !line.startsWith("-") && !line.startsWith("#")) break
                val t = line.trim()
                if (t.startsWith("- {") || t.startsWith("- name:")) count++
            }
        }
        return count
    }

    private fun parseShareUrisOrBase64(input: String): List<ConvertedNode> {
        var text = input
        if (!hasScheme(text)) {
            decodeB64(text)?.takeIf { hasScheme(it) }?.let { text = it }
        }
        return text.replace("\r\n", "\n").lineSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() && !it.startsWith("#") }
            .mapNotNull { parseSingleUri(it) }
            .toList()
    }

    private fun hasScheme(s: String): Boolean {
        val lower = s.lowercase()
        return listOf("ss://", "vmess://", "vless://", "trojan://", "hysteria2://", "hy2://", "tuic://", "socks://", "socks5://")
            .any { lower.contains(it) }
    }

    private fun parseSingleUri(uri: String): ConvertedNode? {
        val lower = uri.lowercase()
        return when {
            lower.startsWith("ss://") -> parseSS(uri)
            lower.startsWith("vmess://") -> parseVMess(uri)
            lower.startsWith("vless://") -> parseVLESS(uri)
            lower.startsWith("trojan://") -> parseTrojan(uri)
            lower.startsWith("hysteria2://") || lower.startsWith("hy2://") -> parseHy2(uri)
            lower.startsWith("tuic://") -> parseTuic(uri)
            else -> null
        }
    }

    private fun parseSS(uri: String): ConvertedNode? {
        val raw = uri.substring(5)
        val name = raw.substringAfter('#', "").let { runCatching { URLDecoder.decode(it, "UTF-8") }.getOrDefault(it) }
        val body = raw.substringBefore('#').substringBefore('?')
        var method = ""; var pw = ""; var host = ""; var port = 0
        if (body.contains("@")) {
            val uRaw = body.substringBeforeLast('@')
            val hp = body.substringAfterLast('@')
            val uDec = decodeB64(uRaw) ?: runCatching { URLDecoder.decode(uRaw, "UTF-8") }.getOrDefault(uRaw)
            if (uDec.contains(":")) {
                method = uDec.substringBefore(':')
                pw = uDec.substringAfter(':')
            }
            splitHostPort(hp)?.let { host = it.first; port = it.second }
        } else {
            val dec = decodeB64(body) ?: return null
            if (!dec.contains("@")) return null
            val u = dec.substringBeforeLast('@')
            val hp = dec.substringAfterLast('@')
            method = u.substringBefore(':'); pw = u.substringAfter(':')
            splitHostPort(hp)?.let { host = it.first; port = it.second }
        }
        if (host.isBlank() || port <= 0 || method.isBlank()) return null
        val fn = name.ifBlank { "SS-$host" }
        val yaml = """
              - name: ${yamlQuote(fn)}
                type: ss
                server: ${yamlQuote(host)}
                port: $port
                cipher: ${yamlQuote(method)}
                password: ${yamlQuote(pw)}
                udp: true
        """.trimIndent()
        return ConvertedNode(fn, "ss", host, port, yaml)
    }

    private fun parseVMess(uri: String): ConvertedNode? {
        val dec = decodeB64(uri.substring(8)) ?: return null
        val obj = runCatching { JSONObject(dec) }.getOrNull() ?: return null
        val server = obj.optString("add")
        val port = obj.optString("port").toIntOrNull() ?: obj.optInt("port", 0)
        val uuid = obj.optString("id")
        if (server.isBlank() || port <= 0 || uuid.isBlank()) return null
        val name = obj.optString("ps").ifBlank { "VMess-$server" }
        val aid = obj.optString("aid").toIntOrNull() ?: 0
        val net = obj.optString("net", "tcp").lowercase()
        val tls = obj.optString("tls").equals("tls", true)
        val sni = obj.optString("sni").ifBlank { obj.optString("host") }
        val path = obj.optString("path", "/")
        val lines = mutableListOf(
            "  - name: ${yamlQuote(name)}",
            "    type: vmess",
            "    server: ${yamlQuote(server)}",
            "    port: $port",
            "    uuid: ${yamlQuote(uuid)}",
            "    alterId: $aid",
            "    cipher: auto",
            "    udp: true"
        )
        if (tls) {
            lines += "    tls: true"
            lines += "    skip-cert-verify: true"
            if (sni.isNotBlank()) lines += "    servername: ${yamlQuote(sni)}"
        }
        if (net == "ws") {
            lines += "    network: ws"
            lines += "    ws-opts:"
            lines += "      path: ${yamlQuote(path.ifBlank { "/" })}"
            val h = obj.optString("host")
            if (h.isNotBlank()) {
                lines += "      headers:"
                lines += "        Host: ${yamlQuote(h)}"
            }
        }
        return ConvertedNode(name, "vmess", server, port, lines.joinToString("\n"))
    }

    private fun parseVLESS(uri: String): ConvertedNode? {
        val u = Uri.parse(uri)
        val server = u.host ?: return null
        val port = u.port; if (port <= 0) return null
        val uuid = u.userInfo ?: return null
        val name = u.fragment?.ifBlank { null } ?: "VLESS-$server"
        val sec = (u.getQueryParameter("security") ?: "none").lowercase()
        val net = (u.getQueryParameter("type") ?: "tcp").lowercase()
        val lines = mutableListOf(
            "  - name: ${yamlQuote(name)}",
            "    type: vless",
            "    server: ${yamlQuote(server)}",
            "    port: $port",
            "    uuid: ${yamlQuote(uuid)}",
            "    udp: true"
        )
        u.getQueryParameter("flow")?.takeIf { it.isNotBlank() }?.let { lines += "    flow: ${yamlQuote(it)}" }
        if (sec == "tls" || sec == "reality") {
            lines += "    tls: true"
            lines += "    client-fingerprint: ${yamlQuote(u.getQueryParameter("fp") ?: "chrome")}"
            u.getQueryParameter("sni")?.takeIf { it.isNotBlank() }?.let { lines += "    servername: ${yamlQuote(it)}" }
            if (sec == "reality") {
                u.getQueryParameter("pbk")?.takeIf { it.isNotBlank() }?.let { pbk ->
                    lines += "    reality-opts:"
                    lines += "      public-key: ${yamlQuote(pbk)}"
                    u.getQueryParameter("sid")?.takeIf { it.isNotBlank() }?.let { lines += "      short-id: ${yamlQuote(it)}" }
                }
            }
        }
        if (net == "ws") {
            lines += "    network: ws"
            lines += "    ws-opts:"
            lines += "      path: ${yamlQuote(u.getQueryParameter("path") ?: "/")}"
        }
        return ConvertedNode(name, "vless", server, port, lines.joinToString("\n"))
    }

    private fun parseTrojan(uri: String): ConvertedNode? {
        val u = Uri.parse(uri)
        val server = u.host ?: return null
        val port = u.port; if (port <= 0) return null
        val pw = u.userInfo ?: return null
        val name = u.fragment?.ifBlank { null } ?: "Trojan-$server"
        val sni = u.getQueryParameter("sni") ?: server
        val skip = u.getQueryParameter("allowInsecure") == "1" || u.getQueryParameter("insecure") == "1"
        val yaml = """
              - name: ${yamlQuote(name)}
                type: trojan
                server: ${yamlQuote(server)}
                port: $port
                password: ${yamlQuote(pw)}
                sni: ${yamlQuote(sni)}
                skip-cert-verify: $skip
                udp: true
        """.trimIndent()
        return ConvertedNode(name, "trojan", server, port, yaml)
    }

    private fun parseHy2(uri: String): ConvertedNode? {
        val norm = if (uri.lowercase().startsWith("hy2://")) "hysteria2://" + uri.substring(6) else uri
        val u = Uri.parse(norm)
        val server = u.host ?: return null
        val port = u.port; if (port <= 0) return null
        val pw = u.userInfo ?: return null
        val name = u.fragment?.ifBlank { null } ?: "Hy2-$server"
        val lines = mutableListOf(
            "  - name: ${yamlQuote(name)}",
            "    type: hysteria2",
            "    server: ${yamlQuote(server)}",
            "    port: $port",
            "    password: ${yamlQuote(pw)}"
        )
        u.getQueryParameter("sni")?.takeIf { it.isNotBlank() }?.let { lines += "    sni: ${yamlQuote(it)}" }
        if (u.getQueryParameter("insecure") == "1" || u.getQueryParameter("allowInsecure") == "1") {
            lines += "    skip-cert-verify: true"
        }
        return ConvertedNode(name, "hysteria2", server, port, lines.joinToString("\n"))
    }

    private fun parseTuic(uri: String): ConvertedNode? {
        val u = Uri.parse(uri)
        val server = u.host ?: return null
        val port = u.port; if (port <= 0) return null
        val ui = u.userInfo ?: return null
        val uuid = ui.substringBefore(':')
        val pw = ui.substringAfter(':', "")
        val name = u.fragment?.ifBlank { null } ?: "TUIC-$server"
        val lines = mutableListOf(
            "  - name: ${yamlQuote(name)}",
            "    type: tuic",
            "    server: ${yamlQuote(server)}",
            "    port: $port",
            "    uuid: ${yamlQuote(uuid)}",
            "    password: ${yamlQuote(pw)}",
            "    congestion-controller: bbr"
        )
        u.getQueryParameter("sni")?.takeIf { it.isNotBlank() }?.let { lines += "    sni: ${yamlQuote(it)}" }
        return ConvertedNode(name, "tuic", server, port, lines.joinToString("\n"))
    }

    private fun parseConf(text: String): List<ConvertedNode> {
        var inProxy = false
        val out = mutableListOf<ConvertedNode>()
        for (raw in text.lineSequence()) {
            val l = raw.trim()
            if (l.isEmpty() || l.startsWith("#") || l.startsWith(";")) continue
            if (l.startsWith("[") && l.endsWith("]")) { inProxy = l.equals("[proxy]", true); continue }
            if (!inProxy || !l.contains("=")) continue
            val alias = l.substringBefore('=').trim()
            val parts = l.substringAfter('=').split(',').map { it.trim() }
            if (parts.size < 3) continue
            val proto = parts[0].lowercase()
            val server = parts[1]
            val port = parts[2].toIntOrNull() ?: continue
            val kv = parts.drop(3).filter { it.contains("=") }.associate {
                it.substringBefore('=').trim().lowercase() to it.substringAfter('=').trim().trim('"')
            }
            if (proto == "ss" || proto == "shadowsocks") {
                val cipher = kv["encrypt-method"] ?: kv["method"] ?: "aes-256-gcm"
                val pw = kv["password"] ?: ""
                val yaml = "  - name: ${yamlQuote(alias)}\n    type: ss\n    server: ${yamlQuote(server)}\n    port: $port\n    cipher: ${yamlQuote(cipher)}\n    password: ${yamlQuote(pw)}\n    udp: true"
                out += ConvertedNode(alias, "ss", server, port, yaml)
            } else if (proto == "trojan") {
                val pw = kv["password"] ?: ""
                val sni = kv["sni"] ?: server
                val yaml = "  - name: ${yamlQuote(alias)}\n    type: trojan\n    server: ${yamlQuote(server)}\n    port: $port\n    password: ${yamlQuote(pw)}\n    sni: ${yamlQuote(sni)}\n    udp: true"
                out += ConvertedNode(alias, "trojan", server, port, yaml)
            }
        }
        return out
    }

    private fun dedupe(nodes: List<ConvertedNode>): List<ConvertedNode> {
        val seen = mutableMapOf<String, Int>()
        return nodes.map { n ->
            val cnt = seen[n.name] ?: 0
            seen[n.name] = cnt + 1
            if (cnt == 0) n else {
                val nn = "${n.name} ${cnt + 1}"
                n.copy(name = nn, yamlBlock = n.yamlBlock.replace("  - name: ${yamlQuote(n.name)}", "  - name: ${yamlQuote(nn)}"))
            }
        }
    }

    private fun splitHostPort(s: String): Pair<String, Int>? {
        val idx = s.lastIndexOf(':')
        if (idx <= 0) return null
        val p = s.substring(idx + 1).toIntOrNull() ?: return null
        return s.substring(0, idx).trim('[', ']') to p
    }

    private fun decodeB64(input: String): String? {
        var s = input.trim().replace('-', '+').replace('_', '/').replace("\n", "").replace("\r", "")
        val rem = s.length % 4
        if (rem != 0) s += "=".repeat(4 - rem)
        return runCatching { String(Base64.decode(s, Base64.DEFAULT), Charsets.UTF_8) }.getOrNull()
    }

    private fun yamlQuote(s: String): String =
        "\"" + s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", " ") + "\""
}
