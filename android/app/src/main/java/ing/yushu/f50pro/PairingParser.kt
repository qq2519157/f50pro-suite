package ing.yushu.f50pro

import android.net.Uri
import org.json.JSONObject

data class PairingPayload(val host: String, val password: String)
data class WifiQrPayload(val ssid: String, val password: String)

object PairingParser {
    fun parse(raw: String): PairingPayload? {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return null

        // 1. f50pro://connect?host=192.168.77.1&password=...
        if (trimmed.lowercase().startsWith("f50pro://")) {
            runCatching {
                val uri = Uri.parse(trimmed)
                val pw = uri.getQueryParameter("password") ?: uri.getQueryParameter("pw")
                if (!pw.isNullOrBlank()) {
                    val host = (uri.getQueryParameter("host") ?: uri.getQueryParameter("ip"))
                        ?.trim()
                        ?.takeIf { it.isNotBlank() } ?: "192.168.77.1"
                    return PairingPayload(host, pw)
                }
            }
        }

        // 2. JSON format (compatible with openwrt-credentials.json directly)
        if (trimmed.startsWith("{")) {
            runCatching {
                val obj = JSONObject(trimmed)
                val pw = obj.optString("password", "").ifBlank { obj.optString("root_password", "") }
                if (pw.isNotBlank()) {
                    val host = obj.optString("host", "")
                        .ifBlank { obj.optString("ip", "") }
                        .ifBlank { obj.optString("router_host", "") }
                        .trim()
                        .ifBlank { "192.168.77.1" }
                    return PairingPayload(host, pw)
                }
            }
        }

        return null
    }

    fun parseWifiQr(raw: String): WifiQrPayload? {
        val trimmed = raw.trim()
        if (!trimmed.startsWith("WIFI:", ignoreCase = true)) return null
        val body = trimmed.substring(5)
        var ssid = ""
        var pass = ""
        val parts = mutableListOf<String>()
        val cur = StringBuilder()
        var escaped = false
        for (ch in body) {
            if (escaped) {
                cur.append(ch)
                escaped = false
            } else if (ch == '\\') {
                escaped = true
            } else if (ch == ';') {
                parts.add(cur.toString())
                cur.setLength(0)
            } else {
                cur.append(ch)
            }
        }
        if (cur.isNotEmpty()) parts.add(cur.toString())
        for (p in parts) {
            when {
                p.startsWith("S:", ignoreCase = true) -> ssid = p.substring(2)
                p.startsWith("P:", ignoreCase = true) -> pass = p.substring(2)
            }
        }
        return if (ssid.isNotBlank()) WifiQrPayload(ssid, pass) else null
    }
}
