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

struct HardenedYAMLResult: Sendable {
    let yaml: String
    let removedFakeNodes: [String]
    let dnsHardened: Bool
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
            let hardened = hardenClashYAML(text)
            let count = countYAMLProxies(hardened.yaml)
            let fakeNote = hardened.removedFakeNodes.isEmpty ? "" : " · 已剔除 \(hardened.removedFakeNodes.count) 个假节点"
            return (hardened.yaml, "已拉取原生 Clash/Mihomo 配置（约 \(count) 个节点\(fakeNote) · 已加固国内 DNS）", true)
        }

        let nodes = deduplicateNames(parseShareURIsOrBase64(text))
        if !nodes.isEmpty {
            let (cleanNodes, removedCount) = filterBogusNodes(nodes)
            let yaml = buildMihomoYAML(from: cleanNodes, title: "从其他代理工具自动转换")
            let fakeNote = removedCount > 0 ? "（已自动剔除 \(removedCount) 个 0.0.0.0/127.0.0.1 假节点）" : ""
            return (yaml, "已将订阅自动转换为 Mihomo 配置（\(cleanNodes.count) 个节点\(fakeNote)）", false)
        }

        let confNodes = deduplicateNames(parseSurgeOrShadowrocketConf(text))
        if !confNodes.isEmpty {
            let (cleanNodes, removedCount) = filterBogusNodes(confNodes)
            let yaml = buildMihomoYAML(from: cleanNodes, title: "从 .conf 订阅自动转换")
            let fakeNote = removedCount > 0 ? "（已自动剔除 \(removedCount) 个假节点）" : ""
            return (yaml, "已将 .conf 配置自动转换为 Mihomo 配置（\(cleanNodes.count) 个节点\(fakeNote)）", false)
        }

        throw ProxyImportError.unrecognizedFormat
    }

    // MARK: - 2b. 5G Pitfall Hardening (Domestic DNS 223.5.5.5 / 119.29.29.29 + Bogus 0.0.0.0 / 127.0.0.1 Node Removal)

    static let domesticDefaultNameservers = ["223.5.5.5", "119.29.29.29"]
    static let domesticProxyNameservers = [
        "223.5.5.5",
        "119.29.29.29",
        "https://dns.alidns.com/dns-query",
        "https://doh.pub/dns-query"
    ]

    static func isBogusProxyServer(_ server: String) -> Bool {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("[") && s.hasSuffix("]") {
            s = String(s.dropFirst().dropLast())
        }
        guard !s.isEmpty else { return false }
        if ["0.0.0.0", "127.0.0.1", "localhost", "::1", "0:0:0:0:0:0:0:1"].contains(s) {
            return true
        }
        if s.hasPrefix("127.") {
            let parts = s.split(separator: ".")
            if parts.count == 4 && parts.allSatisfy({ Int($0).map { (0...255).contains($0) } ?? false }) {
                return true
            }
        }
        return false
    }

    static func filterBogusNodes(_ nodes: [ConvertedProxyNode]) -> (kept: [ConvertedProxyNode], removedCount: Int) {
        let real = nodes.filter { !isBogusProxyServer($0.server) }
        if !real.isEmpty {
            return (real, nodes.count - real.count)
        }
        return (nodes, 0)
    }

    static func hardenClashYAML(_ rawYAML: String) -> HardenedYAMLResult {
        var lines = rawYAML.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var removedFakeNodes: [String] = []

        func findTopSection(_ arr: [String], key: String) -> (start: Int, end: Int)? {
            guard let start = arr.firstIndex(where: { line in
                let t = line.trimmingCharacters(in: .whitespaces)
                guard !line.hasPrefix(" ") && !line.hasPrefix("\t") else { return false }
                if t == "\(key):" { return true }
                if t.hasPrefix("\(key):") {
                    let rest = t.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
                    return rest.isEmpty || rest.hasPrefix("#")
                }
                return false
            }) else { return nil }
            var end = start + 1
            while end < arr.count {
                let l = arr[end]
                if !l.isEmpty && !l.hasPrefix(" ") && !l.hasPrefix("\t") && !l.hasPrefix("#") && !l.hasPrefix("-") {
                    break
                }
                end += 1
            }
            return (start, end)
        }

        func unquoteScalar(_ raw: String) -> String {
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
                return String(s.dropFirst().dropLast())
                    .replacingOccurrences(of: "\\\"", with: "\"")
                    .replacingOccurrences(of: "\\\\", with: "\\")
            }
            return s
        }

        func extractInlineField(_ line: String, field: String) -> String? {
            let pattern = "(?:^|[,\\{]\\s*)\(field)\\s*:\\s*(\"([^\"\\\\]|\\\\.)*\"|'[^']*'|[^,\\}\\]]+)"
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: line) else { return nil }
            return unquoteScalar(String(line[range]))
        }

        func leadingSpaces(_ line: String) -> Int {
            line.prefix(while: { $0 == " " || $0 == "\t" }).count
        }

        // 1. Strip bogus 0.0.0.0 / 127.0.0.1 / 127.x / localhost / ::1 proxies
        if let pSec = findTopSection(lines, key: "proxies") {
            let secLines = Array(lines[(pSec.start + 1)..<pSec.end])
            var chunks: [[String]] = []
            var cur: [String]? = nil
            for l in secLines {
                let t = l.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("- ") || t.hasPrefix("-{") {
                    if let c = cur { chunks.append(c) }
                    cur = [l]
                } else if cur != nil {
                    cur?.append(l)
                } else {
                    chunks.append([l])
                }
            }
            if let c = cur { chunks.append(c) }

            struct ParsedItem { let chunk: [String]; let isProxy: Bool; let bogus: Bool; let name: String }
            let parsed: [ParsedItem] = chunks.map { chunk in
                let first = chunk.first ?? ""
                let ft = first.trimmingCharacters(in: .whitespaces)
                guard ft.hasPrefix("- ") || ft.hasPrefix("-{") else {
                    return ParsedItem(chunk: chunk, isProxy: false, bogus: false, name: "")
                }
                var name = ""
                var server = ""
                if ft.hasPrefix("- {") || ft.hasPrefix("-{") {
                    name = extractInlineField(first, field: "name") ?? ""
                    server = extractInlineField(first, field: "server") ?? ""
                } else {
                    for cl in chunk {
                        let ct = cl.trimmingCharacters(in: .whitespaces)
                        let stripped = ct.hasPrefix("- ") ? String(ct.dropFirst(2)).trimmingCharacters(in: .whitespaces) : ct
                        if name.isEmpty && stripped.hasPrefix("name:") {
                            let v = String(stripped.dropFirst(5)).components(separatedBy: " #").first ?? ""
                            name = unquoteScalar(v)
                        } else if server.isEmpty && stripped.hasPrefix("server:") {
                            let v = String(stripped.dropFirst(7)).components(separatedBy: " #").first ?? ""
                            server = unquoteScalar(v)
                        }
                    }
                }
                return ParsedItem(chunk: chunk, isProxy: true, bogus: isBogusProxyServer(server), name: name)
            }

            let realCount = parsed.filter { $0.isProxy && !$0.bogus }.count
            if realCount > 0 {
                var kept: [String] = []
                for it in parsed {
                    if it.isProxy && it.bogus {
                        if !it.name.isEmpty { removedFakeNodes.append(it.name) }
                    } else {
                        kept.append(contentsOf: it.chunk)
                    }
                }
                lines.replaceSubrange((pSec.start + 1)..<pSec.end, with: kept)
            }
        }

        // 2. Strip removed fake node names from proxy-groups & tighten url-test/fallback intervals
        let bogusSet = Set(removedFakeNodes)
        if let gSec = findTopSection(lines, key: "proxy-groups") {
            let secLines = Array(lines[(gSec.start + 1)..<gSec.end])
            var groups: [[String]] = []
            var cur: [String]? = nil
            for l in secLines {
                let ind = leadingSpaces(l)
                let t = l.trimmingCharacters(in: .whitespaces)
                if ind <= 4 && (t.hasPrefix("- ") || t.hasPrefix("-{")) {
                    if let c = cur { groups.append(c) }
                    cur = [l]
                } else if cur != nil {
                    cur?.append(l)
                } else {
                    groups.append([l])
                }
            }
            if let c = cur { groups.append(c) }

            var rebuilt: [String] = []
            for grp in groups {
                var outGrp = grp
                let joined = grp.joined(separator: "\n").lowercased()
                let isUrlTest = joined.contains("type: url-test")
                let isAutoGroup = isUrlTest || joined.contains("type: fallback") || joined.contains("type: load-balance")

                if !bogusSet.isEmpty {
                    if let pIdx = outGrp.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "proxies:" }) {
                        let baseInd = leadingSpaces(outGrp[pIdx])
                        var pEnd = pIdx + 1
                        while pEnd < outGrp.count {
                            let ln = outGrp[pEnd]
                            let tr = ln.trimmingCharacters(in: .whitespaces)
                            if tr.isEmpty || tr.hasPrefix("#") { pEnd += 1; continue }
                            let ind = leadingSpaces(ln)
                            if ind < baseInd || (ind == baseInd && !tr.hasPrefix("-")) { break }
                            pEnd += 1
                        }
                        let entries = Array(outGrp[(pIdx + 1)..<pEnd])
                        let filtered = entries.filter { ln in
                            let tr = ln.trimmingCharacters(in: .whitespaces)
                            guard tr.hasPrefix("- ") else { return true }
                            let val = String(tr.dropFirst(2)).components(separatedBy: " #").first ?? ""
                            return !bogusSet.contains(unquoteScalar(val))
                        }
                        if filtered.contains(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("- ") }) {
                            outGrp.replaceSubrange((pIdx + 1)..<pEnd, with: filtered)
                        }
                    } else {
                        outGrp = outGrp.map { ln in
                            guard let pRange = ln.range(of: "proxies:"),
                                  let openIdx = ln[pRange.upperBound...].firstIndex(of: "["),
                                  let closeIdx = ln.lastIndex(of: "]"),
                                  openIdx < closeIdx else { return ln }
                            let inside = String(ln[ln.index(after: openIdx)..<closeIdx])
                            let items = inside.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                            let kept = items.filter { !bogusSet.contains(unquoteScalar($0)) }
                            guard !kept.isEmpty else { return ln }
                            return String(ln[...openIdx]) + kept.joined(separator: ", ") + String(ln[closeIdx...])
                        }
                    }
                }

                let firstTrimmed = (outGrp.first ?? "").trimmingCharacters(in: .whitespaces)
                if isAutoGroup && !firstTrimmed.hasPrefix("- {") && !firstTrimmed.hasPrefix("-{") {
                    let keyIndent: String = {
                        for l in outGrp.dropFirst() {
                            let t = l.trimmingCharacters(in: .whitespaces)
                            if !t.isEmpty && !t.hasPrefix("#") && !t.hasPrefix("-") && t.contains(":") {
                                return String(l.prefix(leadingSpaces(l)))
                            }
                        }
                        return "    "
                    }()
                    var hasInterval = false
                    var hasLazy = false
                    var hasTolerance = false
                    outGrp = outGrp.map { ln in
                        let t = ln.trimmingCharacters(in: .whitespaces)
                        if t.hasPrefix("interval:") {
                            hasInterval = true
                            let numStr = String(t.dropFirst(9)).trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? ""
                            if let val = Int(numStr), (val <= 0 || val > 300) {
                                return "\(keyIndent)interval: 300"
                            }
                            return ln
                        }
                        if t.hasPrefix("lazy:") {
                            hasLazy = true
                            return "\(keyIndent)lazy: true"
                        }
                        if t.hasPrefix("tolerance:") {
                            hasTolerance = true
                        }
                        return ln
                    }
                    var extra: [String] = []
                    if !hasInterval { extra.append("\(keyIndent)interval: 300") }
                    if !hasLazy { extra.append("\(keyIndent)lazy: true") }
                    if isUrlTest && !hasTolerance { extra.append("\(keyIndent)tolerance: 80") }
                    if !extra.isEmpty {
                        let ins = outGrp.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("proxies:") }) ?? outGrp.count
                        outGrp.insert(contentsOf: extra, at: max(1, ins))
                    }
                }
                rebuilt.append(contentsOf: outGrp)
            }
            lines.replaceSubrange((gSec.start + 1)..<gSec.end, with: rebuilt)
        }

        // 3. Ensure domestic default-nameserver + proxy-server-nameserver + respect-rules & drop doh.dns.sb
        if let dSec = findTopSection(lines, key: "dns") {
            var sec = Array(lines[(dSec.start + 1)..<dSec.end]).filter { !$0.lowercased().contains("doh.dns.sb") }

            func replaceOrInsertDNSList(_ arr: inout [String], key: String, required: [String], preserveExisting: Bool) {
                if let idx = arr.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\(key):") }) {
                    let indCount = leadingSpaces(arr[idx])
                    let ind = String(arr[idx].prefix(indCount))
                    let rest = arr[idx].trimmingCharacters(in: .whitespaces).dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
                    var end = idx + 1
                    var existing: [String] = []
                    if rest.hasPrefix("[") && rest.hasSuffix("]") {
                        let inner = String(rest.dropFirst().dropLast())
                        existing = inner.split(separator: ",").map { unquoteScalar(String($0)) }.filter { !$0.isEmpty }
                    } else {
                        while end < arr.count {
                            let ln = arr[end]
                            let tr = ln.trimmingCharacters(in: .whitespaces)
                            if tr.isEmpty || tr.hasPrefix("#") { end += 1; continue }
                            let lInd = leadingSpaces(ln)
                            if lInd <= indCount && !tr.hasPrefix("-") { break }
                            if tr.hasPrefix("- ") {
                                let v = String(tr.dropFirst(2)).components(separatedBy: " #").first ?? ""
                                let clean = unquoteScalar(v)
                                if !clean.isEmpty { existing.append(clean) }
                            }
                            end += 1
                        }
                    }
                    var merged = required
                    if preserveExisting {
                        for item in existing where !merged.contains(item) {
                            merged.append(item)
                        }
                    }
                    let replacement = ["\(ind)\(key):"] + merged.map { "\(ind)  - \($0)" }
                    arr.replaceSubrange(idx..<end, with: replacement)
                } else {
                    arr.append("  \(key):")
                    arr.append(contentsOf: required.map { "    - \($0)" })
                }
            }

            replaceOrInsertDNSList(&sec, key: "default-nameserver", required: domesticDefaultNameservers, preserveExisting: true)
            replaceOrInsertDNSList(&sec, key: "proxy-server-nameserver", required: domesticProxyNameservers, preserveExisting: false)

            if let rrIdx = sec.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("respect-rules:") }) {
                let ind = String(sec[rrIdx].prefix(leadingSpaces(sec[rrIdx])))
                sec[rrIdx] = "\(ind)respect-rules: true"
            } else {
                sec.append("  respect-rules: true")
            }

            lines.replaceSubrange((dSec.start + 1)..<dSec.end, with: sec)
        } else {
            let dnsBlock = [
                "dns:",
                "  enable: true",
                "  ipv6: false",
                "  enhanced-mode: fake-ip",
                "  default-nameserver:"
            ] + domesticDefaultNameservers.map { "    - \($0)" } + [
                "  proxy-server-nameserver:"
            ] + domesticProxyNameservers.map { "    - \($0)" } + [
                "  respect-rules: true",
                "  nameserver:",
                "    - https://doh.pub/dns-query",
                "    - https://dns.alidns.com/dns-query"
            ]
            if let pIdx = lines.firstIndex(where: { !$0.hasPrefix(" ") && $0.trimmingCharacters(in: .whitespaces).hasPrefix("proxies:") }) {
                lines.insert(contentsOf: dnsBlock + [""], at: pIdx)
            } else {
                lines.append("")
                lines.append(contentsOf: dnsBlock)
            }
        }

        return HardenedYAMLResult(
            yaml: lines.joined(separator: "\n"),
            removedFakeNodes: removedFakeNodes,
            dnsHardened: true
        )
    }

    // MARK: - 3. Build Production-Ready Mihomo / OpenClash YAML

    static func buildMihomoYAML(from nodes: [ConvertedProxyNode], title: String = "F50Pro 导入配置") -> String {
        let (filtered, _) = filterBogusNodes(nodes)
        let deduped = deduplicateNames(filtered)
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
            lazy: true
            tolerance: 80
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

// MARK: - Magpie-Style Unified Suite Auto-Updater (Pure Foundation, Swift 6 Sendable)

struct SuiteUpdateCheckResult: Sendable, Equatable {
    let ok: Bool
    let reachedServer: Bool
    let offline: Bool
    let hasUpdate: Bool
    let currentVersion: String
    let latestTag: String?
    let downloadURL: String?
    let releaseURL: String?
    let mirrorPrefix: String
    let error: String?
    let pathUsed: String
}

enum F50SuiteUpdater: Sendable {
    static let githubRepo = "qq2519157/f50pro-suite" // fork: own releases
    static let presetMirror = "https://ghfast.top/"
    static let defaultFallbackVersion = "1.9.0"

    private static let stripTails = [
        "https://github.com",
        "http://github.com",
        "https://raw.githubusercontent.com",
        "http://raw.githubusercontent.com"
    ]

    static func validateAndNormalizeMirror(_ raw: String) -> (prefix: String, error: String?) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return ("", nil) }

        let forbiddenChars = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "'\"`$;|&<>\\"))
        if s.rangeOfCharacter(from: forbiddenChars) != nil {
            return ("", "镜像地址不能包含空格或 Shell 特殊字符（如 ; | & $ ` 引号）")
        }

        let lowerInitial = s.lowercased()
        if !lowerInitial.hasPrefix("http://") && !lowerInitial.hasPrefix("https://") {
            s = "https://\(s)"
        }

        let lowerAfterScheme = s.lowercased()
        for tail in stripTails {
            if let range = lowerAfterScheme.range(of: tail), range.lowerBound > lowerAfterScheme.startIndex {
                let offset = lowerAfterScheme.distance(from: lowerAfterScheme.startIndex, to: range.lowerBound)
                let cutIdx = s.index(s.startIndex, offsetBy: offset)
                s = String(s[..<cutIdx])
                break
            }
        }

        if !s.hasSuffix("/") {
            s.append("/")
        }

        guard let url = URL(string: s),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host?.lowercased(),
              !host.isEmpty,
              (host.contains(".") || host == "localhost" || host.contains(":")) else {
            return ("", "镜像前缀格式无效，示例：https://ghfast.top/")
        }

        if host == "github.com" || host == "raw.githubusercontent.com" {
            return ("", "直连 GitHub 请直接留空，无需填写 github.com")
        }

        return (s, nil)
    }

    static func wrapGitHubURL(_ rawURL: String, mirrorPrefix: String) -> String {
        let clean = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = mirrorPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prefix.isEmpty else { return clean }
        let lower = clean.lowercased()
        if lower.hasPrefix("https://github.com/") || lower.hasPrefix("https://raw.githubusercontent.com/") {
            return prefix + clean
        }
        return clean
    }

    static func extractReleaseTag(from text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "/releases/tag/([A-Za-z0-9._-]+)") else { return nil }
        let nsRange = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: nsRange),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range])
    }

    static func parseSemVer(_ raw: String) -> [Int]? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s = String(s.dropFirst())
        }
        if let dash = s.firstIndex(of: "-") {
            s = String(s[..<dash])
        }
        if let plus = s.firstIndex(of: "+") {
            s = String(s[..<plus])
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        var nums: [Int] = []
        nums.reserveCapacity(parts.count)
        for p in parts {
            guard !p.isEmpty, p.allSatisfy(\.isNumber), let n = Int(p) else { return nil }
            nums.append(n)
        }
        return nums
    }

    static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        guard let ca = parseSemVer(candidate), let cu = parseSemVer(current) else { return false }
        let count = max(ca.count, cu.count)
        for i in 0..<count {
            let a = i < ca.count ? ca[i] : 0
            let b = i < cu.count ? cu[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    static func sanitizeShellHost(_ host: String) -> String {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.:[]-")
        guard !trimmed.isEmpty, trimmed.count <= 128,
              trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return "192.168.77.1"
        }
        return trimmed
    }

    static func buildUpgradeCommand(mirrorRaw: String, routerHost: String) -> String {
        let v = validateAndNormalizeMirror(mirrorRaw)
        let mirrorPrefix = v.error == nil ? v.prefix : ""
        let safeHost = sanitizeShellHost(routerHost)
        let scriptURL = wrapGitHubURL("https://raw.githubusercontent.com/\(githubRepo)/main/scripts/install.sh", mirrorPrefix: mirrorPrefix)
        if mirrorPrefix.isEmpty {
            return "curl -fsSL '\(scriptURL)' | sh -s -- --host '\(safeHost)'"
        }
        return "curl -fsSL '\(scriptURL)' | sh -s -- --host '\(safeHost)' --mirror '\(mirrorPrefix)'"
    }

    static func pickReleaseDownloadURL(from json: [String: Any], mirrorPrefix: String) -> (downloadURL: String, releaseURL: String) {
        let tag = (json["tag_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawPage = ((json["html_url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? (tag.isEmpty ? "https://github.com/\(githubRepo)/releases/latest" : "https://github.com/\(githubRepo)/releases/tag/\(tag)")
        var ipaURL = ""
        if let assets = json["assets"] as? [[String: Any]] {
            for asset in assets {
                let name = (asset["name"] as? String) ?? ""
                let url = (asset["browser_download_url"] as? String) ?? ""
                if !url.isEmpty && (name.lowercased().hasSuffix(".ipa") || url.lowercased().hasSuffix(".ipa")) {
                    ipaURL = url
                    break
                }
            }
        }
        let releaseURL = wrapGitHubURL(rawPage, mirrorPrefix: mirrorPrefix)
        let downloadURL = wrapGitHubURL(ipaURL.isEmpty ? rawPage : ipaURL, mirrorPrefix: mirrorPrefix)
        return (downloadURL, releaseURL)
    }

    static func checkForUpdates(
        currentVersion: String,
        mirrorRaw: String,
        session: URLSession = .shared
    ) async -> SuiteUpdateCheckResult {
        let curVer = currentVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? defaultFallbackVersion
            : currentVersion.trimmingCharacters(in: .whitespacesAndNewlines)

        let validation = validateAndNormalizeMirror(mirrorRaw)
        if let err = validation.error {
            return SuiteUpdateCheckResult(
                ok: false, reachedServer: false, offline: false, hasUpdate: false,
                currentVersion: curVer, latestTag: nil, downloadURL: nil, releaseURL: nil,
                mirrorPrefix: "", error: err, pathUsed: "validation"
            )
        }

        let mirrorPrefix = validation.prefix
        let apiURLString = "https://api.github.com/repos/\(githubRepo)/releases/latest"
        var latestTag: String? = nil
        var downloadURL: String? = nil
        var releaseURL: String? = nil
        var reachedServer = false
        var pathUsed = ""

        // Path 1: Direct GitHub API (only when no mirror configured)
        if mirrorPrefix.isEmpty, let apiURL = URL(string: apiURLString) {
            var req = URLRequest(url: apiURL)
            req.timeoutInterval = 7
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("F50Pro-iOS/\(curVer)", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse {
                if http.statusCode == 404 {
                    reachedServer = true
                    pathUsed = "api-404"
                } else if (200...299).contains(http.statusCode),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let tag = (obj["tag_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !tag.isEmpty {
                    reachedServer = true
                    latestTag = tag
                    let picked = pickReleaseDownloadURL(from: obj, mirrorPrefix: "")
                    downloadURL = picked.downloadURL
                    releaseURL = picked.releaseURL
                    pathUsed = "api"
                }
            }
        }

        // Path 2: Mirror-compatible releases/latest redirect URL + 64KB HTML body extraction
        if latestTag == nil && !reachedServer,
           let latestURL = URL(string: "\(mirrorPrefix)https://github.com/\(githubRepo)/releases/latest") {
            var req = URLRequest(url: latestURL)
            req.timeoutInterval = 8
            req.setValue("F50Pro-iOS/\(curVer)", forHTTPHeaderField: "User-Agent")
            req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse {
                if http.statusCode == 404 {
                    reachedServer = true
                    pathUsed = "mirror-404"
                } else if (200...399).contains(http.statusCode) {
                    reachedServer = true
                    var tag = resp.url.flatMap { extractReleaseTag(from: $0.absoluteString) }
                    if tag == nil {
                        let snippetData = data.prefix(65536)
                        if let html = String(data: snippetData, encoding: .utf8) {
                            tag = extractReleaseTag(from: html)
                        }
                    }
                    if let resolved = tag {
                        latestTag = resolved
                        let page = wrapGitHubURL("https://github.com/\(githubRepo)/releases/tag/\(resolved)", mirrorPrefix: mirrorPrefix)
                        releaseURL = page
                        downloadURL = page
                        pathUsed = "mirror-latest"
                    }
                }
            }
        }

        // Path 3: Direct GitHub API metadata fallback when mirror didn't resolve tag (downloads STILL mirror-wrapped)
        if latestTag == nil && !mirrorPrefix.isEmpty, let apiURL = URL(string: apiURLString) {
            var req = URLRequest(url: apiURL)
            req.timeoutInterval = 6
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("F50Pro-iOS/\(curVer)", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse {
                if http.statusCode == 404 {
                    reachedServer = true
                    pathUsed = "api-fallback-404"
                } else if (200...299).contains(http.statusCode),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let tag = (obj["tag_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !tag.isEmpty {
                    reachedServer = true
                    latestTag = tag
                    let picked = pickReleaseDownloadURL(from: obj, mirrorPrefix: mirrorPrefix)
                    downloadURL = picked.downloadURL
                    releaseURL = picked.releaseURL
                    pathUsed = "api-fallback"
                }
            }
        }

        let releasesFallback = wrapGitHubURL("https://github.com/\(githubRepo)/releases", mirrorPrefix: mirrorPrefix)
        guard let finalTag = latestTag else {
            if reachedServer {
                return SuiteUpdateCheckResult(
                    ok: true, reachedServer: true, offline: false, hasUpdate: false,
                    currentVersion: curVer, latestTag: nil, downloadURL: nil, releaseURL: releasesFallback,
                    mirrorPrefix: mirrorPrefix, error: nil, pathUsed: pathUsed.isEmpty ? "no-release" : pathUsed
                )
            }
            return SuiteUpdateCheckResult(
                ok: false, reachedServer: false, offline: true, hasUpdate: false,
                currentVersion: curVer, latestTag: nil, downloadURL: nil, releaseURL: releasesFallback,
                mirrorPrefix: mirrorPrefix, error: "当前无外网连接（纯局域网连入 F50 Pro）或镜像超时", pathUsed: "offline"
            )
        }

        let hasUpdate = isVersion(finalTag, newerThan: curVer)
        let finalRelease = releaseURL ?? wrapGitHubURL("https://github.com/\(githubRepo)/releases/tag/\(finalTag)", mirrorPrefix: mirrorPrefix)
        let finalDownload = downloadURL ?? finalRelease
        return SuiteUpdateCheckResult(
            ok: true, reachedServer: true, offline: false, hasUpdate: hasUpdate,
            currentVersion: curVer, latestTag: finalTag, downloadURL: finalDownload, releaseURL: finalRelease,
            mirrorPrefix: mirrorPrefix, error: nil, pathUsed: pathUsed
        )
    }
}
