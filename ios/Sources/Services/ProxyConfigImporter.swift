import Foundation

// MARK: - Local Zero-Server Proxy Config Importer & Mihomo YAML Generator
// Supports: Shadowrocket (小火箭) sub:// / shadowrocket:// / node URIs / .conf,
// Clash / Stash / Mihomo .yaml, Base64 node lists, Quantumult X / Surge / Loon exports.

enum ImportedConfigKind: Sendable {
    case clashYAML(yaml: String, nodeCountHint: Int)
    case subscriptionURL(url: String, sourceApp: String)
    case parsedNodes(nodes: [ConvertedProxyNode], sourceLabel: String)

    var summaryTitle: String {
        switch self {
        case .clashYAML(_, let count):
            return count > 0 ? "Clash / Mihomo 完整配置（约 \(count) 个节点）" : "Clash / Mihomo 完整 YAML 配置"
        case .subscriptionURL(_, let app):
            return "\(app)订阅链接"
        case .parsedNodes(let nodes, let src):
            return "\(src)（识别到 \(nodes.count) 个节点）"
        }
    }
}

struct ConvertedProxyNode: Identifiable, Sendable {
    let id = UUID()
    var name: String
    let type: String        // ss, vmess, vless, trojan, hysteria2, tuic, socks5
    let server: String
    let port: Int
    let yamlBlock: String   // Ready-to-embed YAML item block (indented under proxies:)
}

enum ProxyImportError: LocalizedError {
    case emptyInput
    case unrecognizedFormat
    case networkFetchFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "未检测到可导入内容，请先在小火箭或其他代理工具中复制订阅/节点，或选择配置文件。"
        case .unrecognizedFormat:
            return "未能识别此格式。支持：订阅链接、Clash/Stash YAML、小火箭节点链接（ss/vmess/vless/trojan/hy2/tuic）、Base64 节点列表或 .conf 文件。"
        case .networkFetchFailed(let msg):
            return "拉取订阅内容失败：\(msg)"
        }
    }
}

enum ProxyConfigImporter {

    // MARK: - 1. Smart Detection & Local Parsing

    static func inspect(_ rawInput: String) throws -> ImportedConfigKind {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ProxyImportError.emptyInput }

        // A. Deep-link wrappers from Shadowrocket / Clash / Stash / Loon / Surge
        if let unwrapped = unwrapAppDeepLink(trimmed) {
            return unwrapped
        }

        // B. Single-line HTTP(S) subscription URL
        if !trimmed.contains("\n"),
           (trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://")),
           URL(string: trimmed) != nil {
            return .subscriptionURL(url: trimmed, sourceApp: "通用机场")
        }

        // C. Full Clash / Mihomo / Stash YAML
        if looksLikeClashYAML(trimmed) {
            let count = countYAMLProxies(trimmed)
            return .clashYAML(yaml: trimmed, nodeCountHint: count)
        }

        // D. Direct share URIs or Base64-encoded URI list (Shadowrocket / V2Ray / QX / Loon)
        let uriNodes = parseShareURIsOrBase64(trimmed)
        if !uriNodes.isEmpty {
            return .parsedNodes(nodes: deduplicateNames(uriNodes), sourceLabel: "小火箭 / 通用节点")
        }

        // E. Shadowrocket / Surge / Loon .conf [Proxy] INI format
        let confNodes = parseSurgeOrShadowrocketConf(trimmed)
        if !confNodes.isEmpty {
            return .parsedNodes(nodes: deduplicateNames(confNodes), sourceLabel: "小火箭 / Surge .conf 配置")
        }

        throw ProxyImportError.unrecognizedFormat
    }

    // MARK: - 2. Fetch Subscription URL Directly on iPhone & Auto-Convert to Mihomo YAML

    static func fetchAndConvertSubscription(urlString: String) async throws -> (yaml: String, summary: String, isNativeClashYAML: Bool) {
        guard let url = URL(string: urlString) else {
            throw ProxyImportError.networkFetchFailed("链接格式无效")
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 18
        // Asking with clash.meta UA lets airports natively serve full Mihomo/Clash YAML when available
        req.setValue("clash.meta", forHTTPHeaderField: "User-Agent")

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw ProxyImportError.networkFetchFailed(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ProxyImportError.networkFetchFailed("HTTP \(http.statusCode)")
        }

        guard let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            throw ProxyImportError.networkFetchFailed("订阅返回内容为空")
        }

        if looksLikeClashYAML(text) {
            let count = countYAMLProxies(text)
            return (text, "已拉取原生 Clash/Mihomo 配置（约 \(count) 个节点）", true)
        }

        let nodes = deduplicateNames(parseShareURIsOrBase64(text))
        if !nodes.isEmpty {
            let yaml = buildMihomoYAML(from: nodes, title: "从其他代理工具自动转换")
            return (yaml, "已将小火箭/通用订阅自动转换为 Mihomo 配置（\(nodes.count) 个节点）", false)
        }

        let confNodes = deduplicateNames(parseSurgeOrShadowrocketConf(text))
        if !confNodes.isEmpty {
            let yaml = buildMihomoYAML(from: confNodes, title: "从 .conf 订阅自动转换")
            return (yaml, "已将 .conf 配置自动转换为 Mihomo 配置（\(confNodes.count) 个节点）", false)
        }

        throw ProxyImportError.unrecognizedFormat
    }

    // MARK: - 3. Build Production-Ready Mihomo / OpenClash YAML

    static func buildMihomoYAML(from nodes: [ConvertedProxyNode], title: String = "F50Pro 导入配置") -> String {
        let deduped = deduplicateNames(nodes)
        let quotedNames = deduped.map { "      - \(yamlQuote($0.name))" }.joined(separator: "\n")
        let proxiesBlock = deduped.map(\.yamlBlock).joined(separator: "\n")

        return """
        # \(title) — Generated locally by F50 Pro iOS App (zero third-party servers)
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
        \(proxiesBlock)

        proxy-groups:
          - name: "🚀 节点选择"
            type: select
            proxies:
              - "♻️ 自动测速"
        \(quotedNames)
              - DIRECT

          - name: "♻️ 自动测速"
            type: url-test
            url: http://www.gstatic.com/generate_204
            interval: 300
            tolerance: 60
            proxies:
        \(quotedNames)

        rules:
          - GEOIP,PRIVATE,DIRECT,no-resolve
          - GEOSITE,cn,DIRECT
          - GEOIP,CN,DIRECT,no-resolve
          - MATCH,🚀 节点选择
        """
    }

    // MARK: - Deep-Link Unwrapper

    private static func unwrapAppDeepLink(_ text: String) -> ImportedConfigKind? {
        let lower = text.lowercased()

        // shadowrocket://add/sub://<base64> or shadowrocket://add/<uri>
        if lower.hasPrefix("shadowrocket://add/") {
            let payload = String(text.dropFirst("shadowrocket://add/".count))
            if payload.lowercased().hasPrefix("sub://"),
               let decoded = decodeSubScheme(payload) {
                return .subscriptionURL(url: decoded, sourceApp: "小火箭 (Shadowrocket)")
            }
            let nodes = parseShareURIsOrBase64(payload)
            if !nodes.isEmpty {
                return .parsedNodes(nodes: deduplicateNames(nodes), sourceLabel: "小火箭分享节点")
            }
        }

        // sub://<base64-url> (Shadowrocket QR code format)
        if lower.hasPrefix("sub://"), let decoded = decodeSubScheme(text) {
            return .subscriptionURL(url: decoded, sourceApp: "小火箭 (Shadowrocket)")
        }

        // clash://install-config?url=... / stash://install-config?url=... / mihomo://...
        if lower.hasPrefix("clash://") || lower.hasPrefix("stash://") || lower.hasPrefix("mihomo://") || lower.hasPrefix("loon://") || lower.hasPrefix("surge://") {
            if let comps = URLComponents(string: text),
               let urlVal = comps.queryItems?.first(where: { $0.name.lowercased() == "url" })?.value,
               !urlVal.isEmpty {
                let decoded = urlVal.removingPercentEncoding ?? urlVal
                let app = lower.hasPrefix("stash://") ? "Stash" :
                          lower.hasPrefix("loon://") ? "Loon" :
                          lower.hasPrefix("surge://") ? "Surge" : "Clash"
                return .subscriptionURL(url: decoded, sourceApp: app)
            }
        }

        return nil
    }

    private static func decodeSubScheme(_ raw: String) -> String? {
        var b64 = String(raw.dropFirst("sub://".count))
        if let hashIdx = b64.firstIndex(of: "#") {
            b64 = String(b64[..<hashIdx])
        }
        if let qIdx = b64.firstIndex(of: "?") {
            b64 = String(b64[..<qIdx])
        }
        guard let decoded = decodeFlexibleBase64(b64)?.trimmingCharacters(in: .whitespacesAndNewlines),
              decoded.hasPrefix("http://") || decoded.hasPrefix("https://") else {
            return nil
        }
        return decoded
    }

    // MARK: - Clash YAML Detection

    private static func looksLikeClashYAML(_ text: String) -> Bool {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).prefix(120)
        var hasProxies = false
        var hasGroupsOrRules = false
        for rawLine in lines {
            let l = rawLine.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("proxies:") || l.hasPrefix("proxy-providers:") { hasProxies = true }
            if l.hasPrefix("proxy-groups:") || l.hasPrefix("rules:") || l.hasPrefix("mixed-port:") || l.hasPrefix("port:") { hasGroupsOrRules = true }
        }
        return hasProxies && hasGroupsOrRules
    }

    private static func countYAMLProxies(_ text: String) -> Int {
        var inProxies = false
        var count = 0
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if rawLine.hasPrefix("proxies:") { inProxies = true; continue }
            if inProxies {
                if !rawLine.isEmpty && !rawLine.hasPrefix(" ") && !rawLine.hasPrefix("-") && !rawLine.hasPrefix("#") {
                    break
                }
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("- {") || trimmed.hasPrefix("- name:") {
                    count += 1
                }
            }
        }
        return count
    }

    // MARK: - Share URI & Base64 Parser (SS / VMess / VLESS+Reality / Trojan / Hysteria2 / TUIC / SOCKS)

    private static func parseShareURIsOrBase64(_ input: String) -> [ConvertedProxyNode] {
        var working = input
        // If no known scheme prefix exists, try decoding as Base64 subscription payload
        if !containsKnownScheme(working), let decoded = decodeFlexibleBase64(working), containsKnownScheme(decoded) {
            working = decoded
        }

        let lines = working
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        var result: [ConvertedProxyNode] = []
        for line in lines {
            if let node = parseSingleURI(line) {
                result.append(node)
            }
        }
        return result
    }

    private static func containsKnownScheme(_ text: String) -> Bool {
        let prefixes = ["ss://", "vmess://", "vless://", "trojan://", "hysteria2://", "hy2://", "tuic://", "socks://", "socks5://"]
        let lower = text.lowercased()
        return prefixes.contains { lower.contains($0) }
    }

    private static func parseSingleURI(_ uri: String) -> ConvertedProxyNode? {
        let lower = uri.lowercased()
        if lower.hasPrefix("ss://") { return parseSS(uri) }
        if lower.hasPrefix("vmess://") { return parseVMess(uri) }
        if lower.hasPrefix("vless://") { return parseVLESS(uri) }
        if lower.hasPrefix("trojan://") { return parseTrojan(uri) }
        if lower.hasPrefix("hysteria2://") || lower.hasPrefix("hy2://") { return parseHysteria2(uri) }
        if lower.hasPrefix("tuic://") { return parseTUIC(uri) }
        if lower.hasPrefix("socks://") || lower.hasPrefix("socks5://") { return parseSocks(uri) }
        return nil
    }

    // Shadowsocks (SIP002 & Legacy Base64)
    private static func parseSS(_ uri: String) -> ConvertedProxyNode? {
        let raw = String(uri.dropFirst("ss://".count))
        var body = raw
        var name = ""
        if let hash = raw.firstIndex(of: "#") {
            name = String(raw[raw.index(after: hash)...]).removingPercentEncoding ?? ""
            body = String(raw[..<hash])
        }
        if let q = body.firstIndex(of: "?") {
            body = String(body[..<q])
        }

        var method = ""
        var password = ""
        var server = ""
        var port = 0

        if let at = body.lastIndex(of: "@") {
            let userInfoRaw = String(body[..<at])
            let hostPort = String(body[body.index(after: at)...])
            let decodedUser = decodeFlexibleBase64(userInfoRaw) ?? (userInfoRaw.removingPercentEncoding ?? userInfoRaw)
            if let colon = decodedUser.firstIndex(of: ":") {
                method = String(decodedUser[..<colon])
                password = String(decodedUser[decodedUser.index(after: colon)...])
            }
            if let hp = splitHostPort(hostPort) {
                server = hp.0; port = hp.1
            }
        } else if let decoded = decodeFlexibleBase64(body), let at = decoded.lastIndex(of: "@") {
            let userPart = String(decoded[..<at])
            let hostPort = String(decoded[decoded.index(after: at)...])
            if let colon = userPart.firstIndex(of: ":") {
                method = String(userPart[..<colon])
                password = String(userPart[userPart.index(after: colon)...])
            }
            if let hp = splitHostPort(hostPort) {
                server = hp.0; port = hp.1
            }
        }

        guard !server.isEmpty, port > 0, !method.isEmpty else { return nil }
        let finalName = name.isEmpty ? "SS-\(server)" : name
        let yaml = """
          - name: \(yamlQuote(finalName))
            type: ss
            server: \(yamlQuote(server))
            port: \(port)
            cipher: \(yamlQuote(method))
            password: \(yamlQuote(password))
            udp: true
        """
        return ConvertedProxyNode(name: finalName, type: "ss", server: server, port: port, yamlBlock: yaml)
    }

    // VMess (Base64 JSON)
    private static func parseVMess(_ uri: String) -> ConvertedProxyNode? {
        let payload = String(uri.dropFirst("vmess://".count))
        guard let decoded = decodeFlexibleBase64(payload),
              let data = decoded.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let server = obj["add"] as? String ?? ""
        let port: Int = {
            if let i = obj["port"] as? Int { return i }
            if let s = obj["port"] as? String, let i = Int(s) { return i }
            return 0
        }()
        let uuid = obj["id"] as? String ?? ""
        guard !server.isEmpty, port > 0, !uuid.isEmpty else { return nil }

        let aid: Int = {
            if let i = obj["aid"] as? Int { return i }
            if let s = obj["aid"] as? String, let i = Int(s) { return i }
            return 0
        }()
        let cipher = (obj["scy"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "auto"
        let net = (obj["net"] as? String ?? "tcp").lowercased()
        let tls = (obj["tls"] as? String ?? "").lowercased() == "tls"
        let sni = (obj["sni"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (obj["host"] as? String ?? "")
        let path = obj["path"] as? String ?? "/"
        let hostHeader = obj["host"] as? String ?? ""
        let ps = (obj["ps"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = ps.isEmpty ? "VMess-\(server)" : ps

        var lines = [
            "  - name: \(yamlQuote(finalName))",
            "    type: vmess",
            "    server: \(yamlQuote(server))",
            "    port: \(port)",
            "    uuid: \(yamlQuote(uuid))",
            "    alterId: \(aid)",
            "    cipher: \(yamlQuote(cipher))",
            "    udp: true"
        ]
        if tls {
            lines.append("    tls: true")
            lines.append("    skip-cert-verify: true")
            if !sni.isEmpty { lines.append("    servername: \(yamlQuote(sni))") }
        }
        if net == "ws" {
            lines.append("    network: ws")
            lines.append("    ws-opts:")
            lines.append("      path: \(yamlQuote(path.isEmpty ? "/" : path))")
            if !hostHeader.isEmpty {
                lines.append("      headers:")
                lines.append("        Host: \(yamlQuote(hostHeader))")
            }
        } else if net == "grpc" {
            lines.append("    network: grpc")
            lines.append("    grpc-opts:")
            lines.append("      grpc-service-name: \(yamlQuote(path))")
        }

        return ConvertedProxyNode(name: finalName, type: "vmess", server: server, port: port, yamlBlock: lines.joined(separator: "\n"))
    }

    // VLESS (including Reality, XTLS Vision, WS, gRPC)
    private static func parseVLESS(_ uri: String) -> ConvertedProxyNode? {
        guard let comps = URLComponents(string: uri),
              let server = comps.host, !server.isEmpty,
              let port = comps.port, port > 0,
              let uuid = comps.user, !uuid.isEmpty else { return nil }

        let q = queryMap(comps)
        let name = (comps.fragment?.removingPercentEncoding ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = name.isEmpty ? "VLESS-\(server)" : name
        let security = (q["security"] ?? "none").lowercased()
        let net = (q["type"] ?? "tcp").lowercased()
        let sni = q["sni"] ?? q["peer"] ?? ""
        let fp = q["fp"] ?? "chrome"
        let flow = q["flow"] ?? ""

        var lines = [
            "  - name: \(yamlQuote(finalName))",
            "    type: vless",
            "    server: \(yamlQuote(server))",
            "    port: \(port)",
            "    uuid: \(yamlQuote(uuid))",
            "    udp: true"
        ]
        if !flow.isEmpty { lines.append("    flow: \(yamlQuote(flow))") }
        if security == "tls" || security == "reality" {
            lines.append("    tls: true")
            lines.append("    client-fingerprint: \(yamlQuote(fp))")
            if !sni.isEmpty { lines.append("    servername: \(yamlQuote(sni))") }
            if security == "tls" && (q["allowInsecure"] == "1" || q["insecure"] == "1") {
                lines.append("    skip-cert-verify: true")
            }
            if security == "reality", let pbk = q["pbk"], !pbk.isEmpty {
                lines.append("    reality-opts:")
                lines.append("      public-key: \(yamlQuote(pbk))")
                if let sid = q["sid"], !sid.isEmpty {
                    lines.append("      short-id: \(yamlQuote(sid))")
                }
            }
        }
        if net == "ws" {
            lines.append("    network: ws")
            lines.append("    ws-opts:")
            lines.append("      path: \(yamlQuote(q["path"] ?? "/"))")
            if let h = q["host"], !h.isEmpty {
                lines.append("      headers:")
                lines.append("        Host: \(yamlQuote(h))")
            }
        } else if net == "grpc" {
            lines.append("    network: grpc")
            lines.append("    grpc-opts:")
            lines.append("      grpc-service-name: \(yamlQuote(q["serviceName"] ?? q["path"] ?? ""))")
        }

        return ConvertedProxyNode(name: finalName, type: "vless", server: server, port: port, yamlBlock: lines.joined(separator: "\n"))
    }

    // Trojan
    private static func parseTrojan(_ uri: String) -> ConvertedProxyNode? {
        guard let comps = URLComponents(string: uri),
              let server = comps.host, !server.isEmpty,
              let port = comps.port, port > 0,
              let password = comps.user, !password.isEmpty else { return nil }

        let q = queryMap(comps)
        let name = (comps.fragment?.removingPercentEncoding ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = name.isEmpty ? "Trojan-\(server)" : name
        let sni = q["sni"] ?? q["peer"] ?? server
        let net = (q["type"] ?? "tcp").lowercased()

        var lines = [
            "  - name: \(yamlQuote(finalName))",
            "    type: trojan",
            "    server: \(yamlQuote(server))",
            "    port: \(port)",
            "    password: \(yamlQuote(password))",
            "    sni: \(yamlQuote(sni))",
            "    skip-cert-verify: \((q["allowInsecure"] == "1" || q["insecure"] == "1") ? "true" : "false")",
            "    udp: true"
        ]
        if net == "ws" {
            lines.append("    network: ws")
            lines.append("    ws-opts:")
            lines.append("      path: \(yamlQuote(q["path"] ?? "/"))")
            if let h = q["host"], !h.isEmpty {
                lines.append("      headers:")
                lines.append("        Host: \(yamlQuote(h))")
            }
        } else if net == "grpc" {
            lines.append("    network: grpc")
            lines.append("    grpc-opts:")
            lines.append("      grpc-service-name: \(yamlQuote(q["serviceName"] ?? ""))")
        }

        return ConvertedProxyNode(name: finalName, type: "trojan", server: server, port: port, yamlBlock: lines.joined(separator: "\n"))
    }

    // Hysteria 2
    private static func parseHysteria2(_ uri: String) -> ConvertedProxyNode? {
        let normalized = uri.lowercased().hasPrefix("hy2://") ? "hysteria2://" + uri.dropFirst(6) : uri
        guard let comps = URLComponents(string: normalized),
              let server = comps.host, !server.isEmpty,
              let port = comps.port, port > 0,
              let password = comps.user, !password.isEmpty else { return nil }

        let q = queryMap(comps)
        let name = (comps.fragment?.removingPercentEncoding ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = name.isEmpty ? "Hy2-\(server)" : name

        var lines = [
            "  - name: \(yamlQuote(finalName))",
            "    type: hysteria2",
            "    server: \(yamlQuote(server))",
            "    port: \(port)",
            "    password: \(yamlQuote(password))"
        ]
        if let sni = q["sni"], !sni.isEmpty { lines.append("    sni: \(yamlQuote(sni))") }
        if q["insecure"] == "1" || q["allowInsecure"] == "1" { lines.append("    skip-cert-verify: true") }
        if let obfs = q["obfs"], !obfs.isEmpty {
            lines.append("    obfs: \(yamlQuote(obfs))")
            if let obfsPw = q["obfs-password"], !obfsPw.isEmpty {
                lines.append("    obfs-password: \(yamlQuote(obfsPw))")
            }
        }

        return ConvertedProxyNode(name: finalName, type: "hysteria2", server: server, port: port, yamlBlock: lines.joined(separator: "\n"))
    }

    // TUIC v5
    private static func parseTUIC(_ uri: String) -> ConvertedProxyNode? {
        guard let comps = URLComponents(string: uri),
              let server = comps.host, !server.isEmpty,
              let port = comps.port, port > 0,
              let uuid = comps.user, !uuid.isEmpty else { return nil }

        let password = comps.password ?? ""
        let q = queryMap(comps)
        let name = (comps.fragment?.removingPercentEncoding ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = name.isEmpty ? "TUIC-\(server)" : name

        var lines = [
            "  - name: \(yamlQuote(finalName))",
            "    type: tuic",
            "    server: \(yamlQuote(server))",
            "    port: \(port)",
            "    uuid: \(yamlQuote(uuid))",
            "    password: \(yamlQuote(password))",
            "    congestion-controller: \(yamlQuote(q["congestion_control"] ?? "bbr"))",
            "    udp-relay-mode: \(yamlQuote(q["udp_relay_mode"] ?? "native"))"
        ]
        if let sni = q["sni"], !sni.isEmpty { lines.append("    sni: \(yamlQuote(sni))") }
        if q["allow_insecure"] == "1" || q["insecure"] == "1" { lines.append("    skip-cert-verify: true") }

        return ConvertedProxyNode(name: finalName, type: "tuic", server: server, port: port, yamlBlock: lines.joined(separator: "\n"))
    }

    // SOCKS5
    private static func parseSocks(_ uri: String) -> ConvertedProxyNode? {
        guard let comps = URLComponents(string: uri),
              let server = comps.host, !server.isEmpty,
              let port = comps.port, port > 0 else { return nil }
        let name = (comps.fragment?.removingPercentEncoding ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = name.isEmpty ? "SOCKS-\(server)" : name
        var lines = [
            "  - name: \(yamlQuote(finalName))",
            "    type: socks5",
            "    server: \(yamlQuote(server))",
            "    port: \(port)",
            "    udp: true"
        ]
        if let u = comps.user, !u.isEmpty { lines.append("    username: \(yamlQuote(u))") }
        if let p = comps.password, !p.isEmpty { lines.append("    password: \(yamlQuote(p))") }
        return ConvertedProxyNode(name: finalName, type: "socks5", server: server, port: port, yamlBlock: lines.joined(separator: "\n"))
    }

    // MARK: - Shadowrocket / Surge / Loon .conf [Proxy] Parser

    private static func parseSurgeOrShadowrocketConf(_ text: String) -> [ConvertedProxyNode] {
        var inProxySection = false
        var nodes: [ConvertedProxyNode] = []

        for rawLine in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                inProxySection = (line.lowercased() == "[proxy]")
                continue
            }
            guard inProxySection, let eq = line.firstIndex(of: "=") else { continue }
            let alias = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
            let rhs = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            let parts = rhs.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 3 else { continue }

            let proto = parts[0].lowercased()
            let server = parts[1]
            guard let port = Int(parts[2]), port > 0 else { continue }

            var kv: [String: String] = [:]
            for p in parts.dropFirst(3) {
                if let e = p.firstIndex(of: "=") {
                    let k = String(p[..<e]).trimmingCharacters(in: .whitespaces).lowercased()
                    let v = String(p[p.index(after: e)...]).trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    kv[k] = v
                }
            }

            if proto == "ss" || proto == "shadowsocks" {
                let cipher = kv["encrypt-method"] ?? kv["method"] ?? (parts.count > 3 ? parts[3] : "aes-256-gcm")
                let pw = kv["password"] ?? (parts.count > 4 ? parts[4] : "")
                let yaml = """
                  - name: \(yamlQuote(alias))
                    type: ss
                    server: \(yamlQuote(server))
                    port: \(port)
                    cipher: \(yamlQuote(cipher))
                    password: \(yamlQuote(pw))
                    udp: true
                """
                nodes.append(ConvertedProxyNode(name: alias, type: "ss", server: server, port: port, yamlBlock: yaml))
            } else if proto == "trojan" {
                let pw = kv["password"] ?? ""
                let sni = kv["sni"] ?? server
                let yaml = """
                  - name: \(yamlQuote(alias))
                    type: trojan
                    server: \(yamlQuote(server))
                    port: \(port)
                    password: \(yamlQuote(pw))
                    sni: \(yamlQuote(sni))
                    skip-cert-verify: \(kv["skip-cert-verify"] == "true" ? "true" : "false")
                    udp: true
                """
                nodes.append(ConvertedProxyNode(name: alias, type: "trojan", server: server, port: port, yamlBlock: yaml))
            } else if proto == "vmess" {
                let uuid = kv["username"] ?? kv["uuid"] ?? ""
                let tls = kv["tls"] == "true"
                let ws = kv["ws"] == "true"
                var lines = [
                    "  - name: \(yamlQuote(alias))",
                    "    type: vmess",
                    "    server: \(yamlQuote(server))",
                    "    port: \(port)",
                    "    uuid: \(yamlQuote(uuid))",
                    "    alterId: 0",
                    "    cipher: auto",
                    "    udp: true"
                ]
                if tls { lines.append("    tls: true"); lines.append("    skip-cert-verify: true") }
                if ws {
                    lines.append("    network: ws")
                    lines.append("    ws-opts:")
                    lines.append("      path: \(yamlQuote(kv["ws-path"] ?? "/"))")
                }
                nodes.append(ConvertedProxyNode(name: alias, type: "vmess", server: server, port: port, yamlBlock: lines.joined(separator: "\n")))
            } else if proto == "socks5" || proto == "socks5-tls" {
                var lines = [
                    "  - name: \(yamlQuote(alias))",
                    "    type: socks5",
                    "    server: \(yamlQuote(server))",
                    "    port: \(port)",
                    "    udp: true"
                ]
                if let u = kv["username"] { lines.append("    username: \(yamlQuote(u))") }
                if let p = kv["password"] { lines.append("    password: \(yamlQuote(p))") }
                nodes.append(ConvertedProxyNode(name: alias, type: "socks5", server: server, port: port, yamlBlock: lines.joined(separator: "\n")))
            }
        }
        return nodes
    }

    // MARK: - Utilities

    private static func deduplicateNames(_ nodes: [ConvertedProxyNode]) -> [ConvertedProxyNode] {
        var seen: [String: Int] = [:]
        return nodes.map { node in
            var copy = node
            let base = node.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let count = seen[base, default: 0]
            seen[base] = count + 1
            if count > 0 {
                let newName = "\(base) \(count + 1)"
                copy.name = newName
                let updatedYAML = node.yamlBlock.replacingOccurrences(
                    of: "  - name: \(yamlQuote(node.name))",
                    with: "  - name: \(yamlQuote(newName))"
                )
                return ConvertedProxyNode(name: newName, type: node.type, server: node.server, port: node.port, yamlBlock: updatedYAML)
            }
            return copy
        }
    }

    private static func splitHostPort(_ str: String) -> (String, Int)? {
        if str.hasPrefix("["), let close = str.firstIndex(of: "]") {
            let host = String(str[str.index(after: str.startIndex)..<close])
            let rest = str[str.index(after: close)...]
            if rest.hasPrefix(":"), let port = Int(rest.dropFirst()) { return (host, port) }
            return nil
        }
        guard let colon = str.lastIndex(of: ":"), let port = Int(str[str.index(after: colon)...]) else { return nil }
        return (String(str[..<colon]), port)
    }

    private static func queryMap(_ comps: URLComponents) -> [String: String] {
        var map: [String: String] = [:]
        for item in comps.queryItems ?? [] {
            if let v = item.value {
                map[item.name] = v.removingPercentEncoding ?? v
            }
        }
        return map
    }

    private static func decodeFlexibleBase64(_ input: String) -> String? {
        var s = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
        let rem = s.count % 4
        if rem != 0 { s += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: s), let str = String(data: data, encoding: .utf8) else { return nil }
        return str
    }

    static func yamlQuote(_ raw: String) -> String {
        let escaped = raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: "")
        return "\"\(escaped)\""
    }
}
