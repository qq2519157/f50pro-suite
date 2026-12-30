import Foundation

// MARK: - Live OpenWrt ubus JSON-RPC + Mihomo REST API Client

enum F50APIError: LocalizedError {
    case invalidHost
    case unauthorized
    case rpcFailure(code: Int, message: String)
    case httpFailure(Int, String)
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .invalidHost: return "路由器地址无效"
        case .unauthorized: return "密码错误或登录已过期，请检查 OpenWrt 密码"
        case .rpcFailure(let code, let msg): return "设备接口返回错误 (\(code))：\(msg)"
        case .httpFailure(let status, let msg): return "请求失败 (HTTP \(status))：\(msg)"
        case .malformedResponse: return "设备返回数据格式异常"
        }
    }
}

private struct JSONBox: @unchecked Sendable {
    let dict: [String: Any]
}

private final class NoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

actor F50ProAPIClient {
    private var host: String = "192.168.77.1"
    private var username: String = "root"
    private var password: String = ""
    private var sessionID: String?
    private var luciCookie: String?
    private var rpcCounter: Int = 1

    private var lastRxBytes: Int64?
    private var lastTxBytes: Int64?
    private var lastRateTS: Double?

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 12
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    private let pollSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 2.5
        cfg.timeoutIntervalForResource = 4.0
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    func invalidateSessions() {
        self.sessionID = nil
        self.luciCookie = nil
        self.lastRxBytes = nil
        self.lastTxBytes = nil
        self.lastRateTS = nil
    }

    func configure(host: String, username: String = "root", password: String) {
        let cleanHost = host
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "http://", with: "")
            .replacingOccurrences(of: "https://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if self.host != cleanHost || self.password != password || self.username != username {
            self.sessionID = nil
            self.luciCookie = nil
            self.lastRxBytes = nil
            self.lastTxBytes = nil
            self.lastRateTS = nil
        }
        self.host = cleanHost.isEmpty ? "192.168.77.1" : cleanHost
        self.username = username.isEmpty ? "root" : username
        self.password = password
    }

    private func ubusURL() throws -> URL {
        guard let url = URL(string: "http://\(host)/ubus") else { throw F50APIError.invalidHost }
        return url
    }

    // MARK: - Core ubus JSON-RPC

    func login(fast: Bool = false) async throws -> String {
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": nextID(),
            "method": "call",
            "params": [
                "00000000000000000000000000000000",
                "session",
                "login",
                ["username": username, "password": password]
            ]
        ]
        let dict = try await postJSON(url: try ubusURL(), body: payload, fast: fast)
        guard let result = dict["result"] as? [Any],
              let code = result.first as? Int,
              code == 0,
              result.count >= 2,
              let body = result[1] as? [String: Any],
              let sid = body["ubus_rpc_session"] as? String else {
            throw F50APIError.unauthorized
        }
        self.sessionID = sid
        return sid
    }

    func ubusCall(object: String, method: String, params: [String: Any] = [:], retryAuth: Bool = true, fast: Bool = false, timeout: TimeInterval? = nil) async throws -> [String: Any] {
        let sid: String
        if let existing = sessionID {
            sid = existing
        } else {
            sid = try await login(fast: fast)
        }

        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": nextID(),
            "method": "call",
            "params": [sid, object, method, params]
        ]
        let dict = try await postJSON(url: try ubusURL(), body: payload, fast: fast, timeout: timeout)

        if let err = dict["error"] as? [String: Any] {
            let code = err["code"] as? Int ?? -1
            let msg = err["message"] as? String ?? "ubus error"
            if (code == -32002 || msg.lowercased().contains("access denied")), retryAuth {
                self.sessionID = nil
                return try await ubusCall(object: object, method: method, params: params, retryAuth: false, fast: fast, timeout: timeout)
            }
            throw F50APIError.rpcFailure(code: code, message: msg)
        }

        guard let result = dict["result"] as? [Any],
              let code = result.first as? Int else {
            throw F50APIError.malformedResponse
        }

        if code == 6 && retryAuth { // UBUS_STATUS_PERMISSION_DENIED
            self.sessionID = nil
            return try await ubusCall(object: object, method: method, params: params, retryAuth: false, fast: fast, timeout: timeout)
        }

        if code != 0 {
            throw F50APIError.rpcFailure(code: code, message: "\(object).\(method) failed")
        }

        if result.count >= 2, let body = result[1] as? [String: Any] {
            return body
        }
        return [:]
    }

    private func ubusCallBox(object: String, method: String, params: [String: Any] = [:], retryAuth: Bool = true, fast: Bool = false) async throws -> JSONBox {
        JSONBox(dict: try await ubusCall(object: object, method: method, params: params, retryAuth: retryAuth, fast: fast))
    }

    private func ubusCallResult(object: String, method: String, params: [String: Any] = [:], fast: Bool = false) async -> Result<JSONBox, Error> {
        do {
            return .success(try await ubusCallBox(object: object, method: method, params: params, fast: fast))
        } catch {
            return .failure(error)
        }
    }

    private func mihomoJSONBox(urlString: String, method: String, secret: String) async throws -> JSONBox {
        JSONBox(dict: try await mihomoJSON(urlString: urlString, method: method, secret: secret))
    }

    // MARK: - Full Snapshot Aggregator

    func fetchSnapshot(previous: DeviceSnapshot? = nil, fast: Bool = false) async throws -> DeviceSnapshot {
        // Ensure valid session once before parallel fan-out
        if sessionID == nil { _ = try await login(fast: fast) }

        async let keysRes  = ubusCallResult(object: "f50pro-keys", method: "get_config", fast: fast)
        async let dashRes  = ubusCallResult(object: "mu300dash", method: "status", params: ["slot": "1"], fast: fast)
        async let sigRes   = try? ubusCallBox(object: "mu300dash", method: "cells", params: ["slot": "1"], fast: fast)
        async let rateRes  = try? ubusCallBox(object: "mu300dash", method: "rates", fast: fast)
        async let repRes   = ubusCallResult(object: "f50pro-repeater", method: "status", fast: fast)
        async let ocRes    = try? ubusCallBox(object: "uci", method: "get", params: ["config": "openclash"], fast: fast)
        async let wifiRes  = try? ubusCallBox(object: "uci", method: "get", params: ["config": "wireless"], fast: fast)
        async let dhcpRes  = try? ubusCallBox(object: "uci", method: "get", params: ["config": "dhcp"], fast: fast)
        async let boardRes  = ubusCallResult(object: "system", method: "board", fast: fast)
        async let sysRes    = try? ubusCallBox(object: "system", method: "info", fast: fast)
        async let hookRes   = try? ubusCallBox(object: "file", method: "read", params: ["path": Self.openClashHookPath], fast: true)
        async let markerRes = try? ubusCallBox(object: "file", method: "stat", params: ["path": Self.openClashChangeMarker], fast: true)

        let keysOutcome  = await keysRes
        let dashOutcome  = await dashRes
        let repOutcome   = await repRes
        let boardOutcome = await boardRes

        let keys       = try? keysOutcome.get().dict
        let dash       = try? dashOutcome.get().dict
        let sig        = await sigRes?.dict
        let rate       = await rateRes?.dict
        let rep        = try? repOutcome.get().dict
        let oc         = await ocRes?.dict
        let wifiUci    = await wifiRes?.dict
        let dhcpUci    = await dhcpRes?.dict
        let board      = try? boardOutcome.get().dict
        let sysInfo    = await sysRes?.dict
        let hookRead   = await hookRes?.dict
        let markerStat = await markerRes?.dict

        if keys == nil && dash == nil && rep == nil && board == nil && sysInfo == nil && oc == nil {
            // Propagate real network/auth failure immediately without a redundant second timeout
            if case .failure(let err) = boardOutcome { throw err }
            if case .failure(let err) = keysOutcome { throw err }
            if case .failure(let err) = dashOutcome { throw err }
            if case .failure(let err) = repOutcome { throw err }
            throw F50APIError.malformedResponse
        }

        // Start from previous live snapshot so a partial sub-RPC hiccup never resets UI fields to defaults
        var snap = previous ?? DeviceSnapshot()

        // 0. Auto-detect Device Capabilities & Profile (F50 Pro flagship -> ZTE mu300 -> Generic OpenWrt)
        let hasKeys = keys != nil
        let hasDash = dash != nil
        let hasRep  = rep != nil
        let hasOC   = oc != nil

        snap.capabilities = DeviceCapabilities(
            supportsF50ProKeys: hasKeys,
            supportsMu300Dash: hasDash,
            supportsRepeater: hasRep,
            supportsDualBoot: hasKeys,
            supportsAddons: hasKeys,
            supportsOpenClash: hasOC || hasKeys
        )
        if hasKeys || hasRep {
            snap.deviceProfile = .f50Pro
        } else if hasDash {
            snap.deviceProfile = .zteMu300
        } else {
            snap.deviceProfile = .genericOpenWrt
        }

        // 0b. Standard OpenWrt system.board + system.info fallback (works across ALL OpenWrt routers!)
        if let b = board {
            if let model = b["model"] as? String, !model.isEmpty {
                snap.model = snap.deviceProfile == .f50Pro ? "ZTE F50 Pro" : model
            }
            if let rel = b["release"] as? [String: Any] {
                let dist = rel["distribution"] as? String ?? "OpenWrt"
                let ver = rel["version"] as? String ?? ""
                if !ver.isEmpty {
                    snap.openwrtRelease = "\(dist) \(ver)"
                    if !hasDash { snap.kernel = snap.openwrtRelease }
                }
            }
            if !hasDash, let k = b["kernel"] as? String, !k.isEmpty {
                snap.kernel = "OpenWrt · \(k.split(separator: "-").first.map(String.init) ?? k)"
            }
        }
        if !hasDash, let sinfo = sysInfo {
            snap.uptimeSeconds = intVal(sinfo["uptime"], fallback: snap.uptimeSeconds)
            if let mem = sinfo["memory"] as? [String: Any] {
                let totalB = int64Val(mem["total"])
                let availB = int64Val(mem["available"]) > 0 ? int64Val(mem["available"]) : int64Val(mem["free"])
                if totalB > 0 { snap.memTotalMB = Int(totalB / 1_048_576) }
                if availB > 0 { snap.memAvailMB = Int(availB / 1_048_576) }
            }
        }

        // 1. Parse mu300dash.status
        if let info = dash?["info"] as? [String: Any] {
            snap.uptimeSeconds = intVal(info["uptime"])
            if let k = info["kernel"] as? String {
                snap.kernel = "OpenWrt · \(k.split(separator: "-").first.map(String.init) ?? k)"
            }
            if let temps = info["temps"] as? [String: Any] {
                snap.socTempC = doubleVal(temps["soc"], fallback: snap.socTempC)
                snap.modemTempC = doubleVal(temps["modem"], fallback: snap.modemTempC)
            }
            if let mem = info["mem"] as? [String: Any] {
                snap.memTotalMB = intVal(mem["total_kb"]) / 1024
                snap.memAvailMB = intVal(mem["avail_kb"]) / 1024
            }
            if let storage = info["storage"] as? [String: Any] {
                snap.storageTotalMB = max(1, intVal(storage["total_kb"]) / 1024)
                snap.storageUsedMB = intVal(storage["used_kb"]) / 1024
            }
            if let wan = info["wan"] as? [String: Any] {
                let wanUp = intVal(wan["up"]) == 1 || (wan["up"] as? Bool == true)
                let ip4 = wan["ip4"] as? String ?? ""
                let ip6 = wan["ip6"] as? String ?? ""
                let mobileUp = ((info["net"] as? [String: Any])?["mobile"] as? [String: Any]).map {
                    intVal($0["up"]) == 1 || ($0["up"] as? Bool == true)
                } ?? false
                snap.cellularOnline = wanUp || mobileUp || !ip4.isEmpty
                snap.wanIPv4 = ip4
                snap.wanIPv6 = ip6
            }
            if let wifi = info["wifi"] as? [String: Any] {
                if let ssid = wifi["ssid"] as? String, !ssid.isEmpty { snap.apSSID = ssid }
                if let ch = wifi["channel"] as? String { snap.apChannel = ch }
                if let b = wifi["band"] as? String { snap.apBand = b.lowercased() == "5g" ? "5GHz" : "2.4GHz" }
            }
            if let lan = info["lan"] as? [String: Any], let list = lan["list"] as? [[String: Any]] {
                snap.apClients = list.map {
                    ConnectedClient(
                        host: ($0["host"] as? String)?.isEmpty == false ? ($0["host"] as! String) : "未知设备",
                        ip: $0["ip"] as? String ?? "",
                        mac: $0["mac"] as? String ?? ""
                    )
                }
            }
            if let traffic = info["traffic"] as? [String: Any] {
                snap.todayUsedBytes = int64Val(traffic["today_used"])
                snap.monthUsedBytes = int64Val(traffic["month_used"])
            }
        }

        // 2. Parse 5G NR / LTE Signal & Operator (prefer mu300dash.cells, fallback to dash.cell / dash.sig)
        let primaryCell = (sig?["cell"] as? [String: Any]) ?? (dash?["cell"] as? [String: Any])
        let liveSigWrap = dash?["sig"] as? [String: Any]
        if let cell = primaryCell {
            if let op = cell["operator"] as? [String: Any] {
                let plmn = op["plmn"] as? String
                let name = op["name"] as? String
                snap.operatorName = (name?.isEmpty == false ? name! : SimCardInfo.operatorLabel(from: plmn))
                let act = intVal(op["act"])
                snap.networkType = act >= 11 ? "5G SA" : (act >= 7 ? "4G LTE" : "蜂窝网络")
            }
            if let reg = (cell["reg5g"] as? [String: Any]) ?? (cell["reg"] as? [String: Any]) {
                let stat = intVal(reg["stat"])
                if stat == 1 || stat == 5 {
                    snap.cellularOnline = true
                }
            }
            if let s = (liveSigWrap?["sig"] as? [String: Any]) ?? (cell["sig"] as? [String: Any]) {
                let src = ((liveSigWrap?["sig_src"] as? String) ?? (cell["sig_src"] as? String) ?? "nr").lowercased()
                let bandNum = intVal(s["band"])
                if bandNum > 0 {
                    snap.band = src == "nr" ? "n\(bandNum)" : "B\(bandNum)"
                }
                snap.bandwidthMHz = intVal(s["bw_mhz"], fallback: snap.bandwidthMHz)
                snap.pci = intVal(s["pci"], fallback: snap.pci)
                snap.arfcn = intVal(s["arfcn"], fallback: snap.arfcn)
                snap.rsrp = doubleVal(s["rsrp"], fallback: snap.rsrp)
                snap.rsrq = doubleVal(s["rsrq"], fallback: snap.rsrq)
                snap.sinr = doubleVal(s["sinr"], fallback: snap.sinr)
            }
            if let qos = cell["qos"] as? [String: Any] {
                snap.qosDownMbps = intVal(qos["dl"], fallback: 1000)
                snap.qosUpMbps = intVal(qos["ul"], fallback: 100)
            }
        }

        // 3. Parse live throughput delta from mu300dash.rates
        if let r = rate {
            let rx = int64Val(r["rx"])
            let tx = int64Val(r["tx"])
            let ts = doubleVal(r["ts"], fallback: Date().timeIntervalSince1970)
            if let pRx = lastRxBytes, let pTx = lastTxBytes, let pTs = lastRateTS, ts > pTs {
                let dt = ts - pTs
                snap.downBps = max(0, Double(rx - pRx) / dt)
                snap.upBps = max(0, Double(tx - pTx) / dt)
            }
            lastRxBytes = rx
            lastTxBytes = tx
            lastRateTS = ts
        }

        // 4. Parse f50pro-keys (LED live colors + effects, OpenClash live state, 4-SIM cache)
        if let k = keys {
            if let ledLive = k["led_live"] as? [String: Any] {
                snap.wifiLED = LEDColor(apiValue: ledLive["wifi_color"] as? String)
                snap.wifiLEDEffect = LEDEffect(apiValue: ledLive["wifi_effect"] as? String)
                snap.netLED = LEDColor(apiValue: ledLive["net_color"] as? String)
                snap.netLEDEffect = LEDEffect(apiValue: ledLive["net_effect"] as? String)
                snap.matchedLEDName = ledLive["matched_rule_name"] as? String ?? snap.matchedLEDName
                let matchedId = ledLive["matched_rule_id"] as? String ?? ""
                if let rules = k["led_rules"] as? [[String: Any]] {
                    snap.ledRules = rules.map { rule in
                        let rid = rule["id"] as? String ?? UUID().uuidString
                        return LEDRuleInfo(
                            id: rid,
                            name: rule["name"] as? String ?? rid,
                            wifiColor: LEDColor(apiValue: rule["wifi_color"] as? String),
                            wifiEffect: LEDEffect(apiValue: rule["wifi_effect"] as? String),
                            netColor: LEDColor(apiValue: rule["net_color"] as? String),
                            netEffect: LEDEffect(apiValue: rule["net_effect"] as? String),
                            isMatched: rid == matchedId
                        )
                    }
                }
            }
            if let live = k["live"] as? [String: Any] {
                snap.openClashRunning = (live["openclash_running"] as? Bool) ?? (live["openclash_enabled"] as? Bool) ?? snap.openClashRunning
                snap.dataMode = live["data_mode"] as? String ?? snap.dataMode
                snap.activeCard = intVal(live["active_card"], fallback: 4)

                let simCache = live["sim_cache"] as? [String: Any]
                let details = simCache?["details"] as? [String: Any] ?? [:]
                let cardOrder: [(Int, String, String, Bool)] = [
                    (4, "B", "外置 SIM 1", true),
                    (1, "B", "内置 SIM 2", false),
                    (0, "A", "内置 SIM 1", false),
                    (3, "A", "外置 SIM 2", true)
                ]
                snap.simCards = cardOrder.map { (cid, ch, label, isExt) in
                    let d = details["\(cid)"] as? [String: Any]
                    let valid = d?["valid"] as? Bool ?? (cid == snap.activeCard && snap.cellularOnline)
                    let opCode = d?["operator"] as? String
                    let statusStr = d?["status"] as? String ?? ""
                    let opText: String
                    if let opCode, !opCode.isEmpty {
                        opText = SimCardInfo.operatorLabel(from: opCode)
                    } else if statusStr == "no_sim" {
                        opText = "未插卡"
                    } else if !isExt {
                        opText = "内置待激活"
                    } else {
                        opText = valid ? "已就绪" : "无有效卡"
                    }
                    return SimCardInfo(
                        cardId: cid,
                        channel: ch,
                        label: label,
                        isExternal: isExt,
                        isValid: valid,
                        isActive: cid == snap.activeCard,
                        operatorName: opText
                    )
                }
            }
        }

        // 5. Parse f50pro-repeater.status
        if let r = rep {
            if let rm = r["route_mode"] as? String, let parsed = RouteMode(rawValue: rm) {
                snap.routeMode = parsed
            }
            if let sta = r["sta"] as? [String: Any] {
                snap.repeaterConnected = sta["connected"] as? Bool ?? false
                snap.repeaterSSID = sta["ssid"] as? String ?? ""
                snap.repeaterIP = sta["ip"] as? String ?? ""
            }
            if let ap = r["ap"] as? [String: Any], let ssid = ap["ssid"] as? String, !ssid.isEmpty {
                snap.apSSID = ssid
            }
        }

        // 5b. Dynamic live Wi-Fi SSID & password from UCI (supports default_radio0 + any generic OpenWrt AP iface!)
        if let wvals = wifiUci?["values"] as? [String: Any] {
            var chosenAP: [String: Any]? = wvals["default_radio0"] as? [String: Any]
            if chosenAP == nil {
                // Scan all wifi-iface sections with mode == "ap" (prefer enabled, non-empty ssid)
                let apSections = wvals.values.compactMap { $0 as? [String: Any] }.filter {
                    ($0[".type"] as? String) == "wifi-iface" &&
                    (($0["mode"] as? String) ?? "ap") == "ap" &&
                    (($0["disabled"] as? String) ?? "0") != "1"
                }
                chosenAP = apSections.first(where: { !($0["ssid"] as? String ?? "").isEmpty }) ?? apSections.first
            }
            if let ap = chosenAP {
                if let key = ap["key"] as? String { snap.apPassword = key }
                if let ssid = ap["ssid"] as? String, !ssid.isEmpty { snap.apSSID = ssid }
            }
        }

        // 6. Parse OpenClash UCI config, subscriptions & read-only Network Optimization Audit
        var ocCfg: [String: Any]? = nil
        if let values = oc?["values"] as? [String: Any] {
            if let cfg = values["config"] as? [String: Any] {
                ocCfg = cfg
                snap.mihomoPort = Int(cfg["cn_port"] as? String ?? "9090") ?? 9090
                snap.mihomoSecret = cfg["dashboard_password"] as? String ?? ""
                snap.configPath = cfg["config_path"] as? String ?? snap.configPath
                if let pm = cfg["proxy_mode"] as? String, let parsed = ProxyMode(rawValue: pm.lowercased()) {
                    snap.proxyMode = parsed
                }
            }
            var subs: [SubscriptionItem] = []
            for (secKey, rawVal) in values {
                guard let dict = rawVal as? [String: Any],
                      (dict[".type"] as? String) == "config_subscribe" else { continue }
                subs.append(SubscriptionItem(
                    sectionId: secKey,
                    name: dict["name"] as? String ?? "未命名订阅",
                    address: dict["address"] as? String ?? "",
                    enabled: (dict["enabled"] as? String ?? "1") != "0"
                ))
            }
            snap.subscriptions = subs.sorted { $0.name < $1.name }
        }

        // 6b. On generic OpenWrt / ZTE mu300 without f50pro-keys, probe Mihomo :9090 to reflect live proxy status
        if !hasKeys {
            let ver = try? await mihomoJSONBox(
                urlString: "http://\(host):\(snap.mihomoPort)/version",
                method: "GET",
                secret: snap.mihomoSecret
            )
            if let vStr = ver?.dict["version"] as? String, !vStr.isEmpty {
                snap.openClashRunning = true
                snap.mihomoVersion = vStr
                snap.capabilities.supportsOpenClash = true
            } else if let cfg = ocCfg {
                snap.openClashRunning = (cfg["enable"] as? String) == "1"
            } else {
                snap.openClashRunning = false
            }
            snap.wifiLED = hasDash && snap.cellularOnline ? .yellow : .cyan
            snap.netLED = snap.openClashRunning ? .purple : .green
        }

        // 6c. Network Optimization Audit (LAN IPv6, Dual AAAA, Low-heat/Speed, DNS+Fake-Node Hook & /tmp/openclash.change)
        if dhcpUci != nil || ocCfg != nil {
            let dhcpVals = dhcpUci?["values"] as? [String: Any] ?? [:]
            let lanSec = dhcpVals["lan"] as? [String: Any] ?? [:]
            let raDisabled = (lanSec["ra"] as? String ?? "") == "disabled"
            let dhcpv6Disabled = (lanSec["dhcpv6"] as? String ?? "") == "disabled"
            let ndpDisabled = (lanSec["ndp"] as? String ?? "") == "disabled"

            var dnsmasqKey = ""
            var dnsmasqSec: [String: Any] = [:]
            for (k, v) in dhcpVals {
                if let dict = v as? [String: Any], (dict[".type"] as? String) == "dnsmasq" {
                    dnsmasqKey = k
                    dnsmasqSec = dict
                    break
                }
            }
            let dnsmasqAAAA = (dnsmasqSec["filter_aaaa"] as? String ?? "0") == "1"
            let ocAAAA = (ocCfg?["filter_aaaa_dns"] as? String ?? "0") == "1"
            let cnIP = (ocCfg?["china_ip_route"] as? String ?? "0") == "1"
            let sniffer = (ocCfg?["enable_meta_sniffer"] as? String ?? "0") == "1"
            let snifferPure = (ocCfg?["enable_meta_sniffer_pure_ip"] as? String ?? "0") == "1"
            let tcpCC = (ocCfg?["enable_tcp_concurrent"] as? String ?? "0") == "1"
            let uDelay = (ocCfg?["enable_unified_delay"] as? String ?? "0") == "1"
            let autoUp = (ocCfg?["auto_update"] as? String ?? "0") == "1"

            let hookText = hookRead?["data"] as? String ?? ""
            let hookInstalled = hookText.contains("proxy-server-nameserver") && hookText.contains("223.5.5.5")
            let markerExists = (markerStat?["type"] as? String) == "file" || markerStat?["size"] != nil

            snap.networkAudit = NetworkOptimizationAudit(
                available: true,
                lanIPv6Disabled: raDisabled && dhcpv6Disabled && ndpDisabled,
                aaaaFiltered: ocCfg != nil ? (ocAAAA && dnsmasqAAAA) : dnsmasqAAAA,
                chinaIPRouteEnabled: cnIP,
                snifferAndSpeedEnabled: sniffer && snifferPure && tcpCC && uDelay,
                autoUpdateEnabled: autoUp,
                overwriteHookInstalled: hookInstalled,
                changeMarkerClear: !markerExists,
                dnsmasqSection: dnsmasqKey
            )
        }

        return snap
    }

    // MARK: - 5G Pitfall Self-Healing & OpenClash Change Marker Hygiene

    static let openClashHookPath = "/etc/openclash/custom/openclash_custom_overwrite.sh"
    static let openClashChangeMarker = "/tmp/openclash.change"

    static let openClashOverwriteHookScript = """
    #!/bin/sh
    # F50 Pro OpenClash permanent overwrite hook:
    # 1. Prevents China 5G DNS deadlock by ensuring domestic default/proxy-server-nameserver + respect-rules
    # 2. Removes blackholed doh.dns.sb from fallback & nameserver lists
    # 3. Strips bogus 0.0.0.0 / 127.0.0.1 / 127.x / localhost / ::1 fake nodes from proxies & groups
    # 4. Tightens url-test / fallback / load-balance interval to 300s (5 min) with lazy:true & tolerance:80
    CONFIG_FILE="$1"
    [ -f "$CONFIG_FILE" ] || exit 0
    command -v ruby >/dev/null 2>&1 || exit 0

    ruby -ryaml -E UTF-8 -e '
      path = ARGV[0]
      cfg = YAML.load_file(path)
      exit 0 unless cfg.is_a?(Hash)

      def bogus_server?(srv)
        s = srv.to_s.strip.downcase.gsub(/\\A\\[|\\]\\z/, "")
        return true if ["0.0.0.0", "127.0.0.1", "localhost", "::1", "0:0:0:0:0:0:0:1"].include?(s)
        return true if s.start_with?("127.")
        false
      end

      cfg["dns"] ||= {}
      if cfg["dns"].is_a?(Hash)
        existing_def = cfg["dns"]["default-nameserver"].is_a?(Array) ? cfg["dns"]["default-nameserver"].map(&:to_s) : []
        cfg["dns"]["default-nameserver"] = (["223.5.5.5", "119.29.29.29"] + existing_def).uniq
        cfg["dns"]["proxy-server-nameserver"] = [
          "223.5.5.5",
          "119.29.29.29",
          "https://dns.alidns.com/dns-query",
          "https://doh.pub/dns-query"
        ]
        cfg["dns"]["respect-rules"] = true
        ["fallback", "nameserver"].each do |k|
          if cfg["dns"][k].is_a?(Array)
            cfg["dns"][k].reject! { |u| u.to_s.include?("doh.dns.sb") }
          end
        end
      end

      if cfg["proxies"].is_a?(Array)
        bogus = cfg["proxies"]
          .select { |p| p.is_a?(Hash) && bogus_server?(p["server"]) }
          .map { |p| p["name"] }
          .compact
        real_proxies = cfg["proxies"].reject { |p| p.is_a?(Hash) && bogus_server?(p["server"]) }
        cfg["proxies"] = real_proxies unless real_proxies.empty?

        if cfg["proxy-groups"].is_a?(Array)
          cfg["proxy-groups"].each do |g|
            next unless g.is_a?(Hash) && g["proxies"].is_a?(Array)
            unless bogus.empty?
              filtered = g["proxies"].reject { |n| bogus.include?(n) }
              g["proxies"] = filtered unless filtered.empty?
            end
            gtype = g["type"].to_s
            if ["url-test", "fallback", "load-balance"].include?(gtype)
              if g["interval"].to_i > 300 || g["interval"].nil? || g["interval"].to_i <= 0
                g["interval"] = 300
              end
              g["lazy"] = true
              g["tolerance"] = 80 if gtype == "url-test"
            end
          end
        end
      end

      File.write(path, YAML.dump(cfg))
    ' "$CONFIG_FILE"
    """

    @discardableResult
    func clearOpenClashChangeMarker() async -> Bool {
        if (try? await ubusCall(object: "file", method: "remove", params: ["path": Self.openClashChangeMarker], fast: true)) != nil {
            return true
        }
        if (try? await ubusCall(object: "file", method: "exec", params: ["command": "/bin/rm", "params": ["-f", Self.openClashChangeMarker]], fast: true)) != nil {
            return true
        }
        return false
    }

    func applyNetworkOptimizations(existingBackup: NetworkOptimizationBackup?, openClashRunning: Bool) async throws -> NetworkOptimizationApplyReport {
        async let dhcpRes = try? ubusCallBox(object: "uci", method: "get", params: ["config": "dhcp"])
        async let ocRes   = try? ubusCallBox(object: "uci", method: "get", params: ["config": "openclash"])
        let dhcpVals = (await dhcpRes?.dict)?["values"] as? [String: Any]
        let ocVals = (await ocRes?.dict)?["values"] as? [String: Any]
        guard dhcpVals != nil || ocVals != nil else {
            throw F50APIError.rpcFailure(code: 0, message: "未能读取路由器 dhcp / openclash 配置")
        }

        var dnsmasqKey = ""
        var dnsmasqSec: [String: Any] = [:]
        if let dhcpVals {
            for (k, v) in dhcpVals {
                if let dict = v as? [String: Any], (dict[".type"] as? String) == "dnsmasq" {
                    dnsmasqKey = k
                    dnsmasqSec = dict
                    break
                }
            }
        }
        let lanSec = dhcpVals?["lan"] as? [String: Any] ?? [:]
        let ocCfg = ocVals?["config"] as? [String: Any] ?? [:]

        let backup: NetworkOptimizationBackup? = existingBackup ?? NetworkOptimizationBackup(
            savedAt: Date(),
            dnsmasqSection: dnsmasqKey,
            dhcpLanRA: lanSec["ra"] as? String ?? "",
            dhcpLanDHCPv6: lanSec["dhcpv6"] as? String ?? "",
            dhcpLanNDP: lanSec["ndp"] as? String ?? "",
            dnsmasqFilterAAAA: dnsmasqSec["filter_aaaa"] as? String ?? "",
            ocFilterAAAA: ocCfg["filter_aaaa_dns"] as? String ?? "",
            ocChinaIP: ocCfg["china_ip_route"] as? String ?? "",
            ocSniffer: ocCfg["enable_meta_sniffer"] as? String ?? "",
            ocSnifferPureIP: ocCfg["enable_meta_sniffer_pure_ip"] as? String ?? "",
            ocTcpConcurrent: ocCfg["enable_tcp_concurrent"] as? String ?? "",
            ocUnifiedDelay: ocCfg["enable_unified_delay"] as? String ?? "",
            ocAutoUpdate: ocCfg["auto_update"] as? String ?? "",
            ocAutoUpdateTime: ocCfg["auto_update_time"] as? String ?? ""
        )

        if dhcpVals != nil {
            _ = try await ubusCall(object: "uci", method: "set", params: [
                "config": "dhcp",
                "section": "lan",
                "values": ["ra": "disabled", "dhcpv6": "disabled", "ndp": "disabled"]
            ])
            if !dnsmasqKey.isEmpty {
                _ = try await ubusCall(object: "uci", method: "set", params: [
                    "config": "dhcp",
                    "section": dnsmasqKey,
                    "values": ["filter_aaaa": "1"]
                ])
            }
            _ = try await ubusCall(object: "uci", method: "commit", params: ["config": "dhcp"])
        }

        if ocVals != nil {
            _ = try await ubusCall(object: "uci", method: "set", params: [
                "config": "openclash",
                "section": "config",
                "values": [
                    "filter_aaaa_dns": "1",
                    "china_ip_route": "1",
                    "enable_meta_sniffer": "1",
                    "enable_meta_sniffer_pure_ip": "1",
                    "enable_tcp_concurrent": "1",
                    "enable_unified_delay": "1",
                    "auto_update": "1",
                    "auto_update_time": "4"
                ]
            ])
            _ = try await ubusCall(object: "uci", method: "commit", params: ["config": "openclash"])
        }

        let hookWritten = (try? await ubusCall(object: "file", method: "write", params: [
            "path": Self.openClashHookPath,
            "data": Self.openClashOverwriteHookScript,
            "mode": 493
        ])) != nil

        let markerCleared = await clearOpenClashChangeMarker()

        _ = try? await ubusCall(object: "rc", method: "init", params: ["name": "odhcpd", "action": "restart"])
        _ = try? await ubusCall(object: "rc", method: "init", params: ["name": "dnsmasq", "action": "restart"])
        if openClashRunning {
            try? await restartOpenClashViaLuCI()
        }

        return NetworkOptimizationApplyReport(
            backup: backup,
            hookWritten: hookWritten,
            changeMarkerCleared: markerCleared
        )
    }

    private func restoreUciSection(config: String, section: String, map: [String: String]) async throws {
        var sets: [String: String] = [:]
        for (k, v) in map {
            if v.isEmpty {
                _ = try? await ubusCall(object: "uci", method: "delete", params: [
                    "config": config, "section": section, "option": k
                ])
            } else {
                sets[k] = v
            }
        }
        if !sets.isEmpty {
            _ = try await ubusCall(object: "uci", method: "set", params: [
                "config": config, "section": section, "values": sets
            ])
        }
    }

    func rollbackNetworkOptimizations(_ backup: NetworkOptimizationBackup, openClashRunning: Bool) async throws {
        try await restoreUciSection(config: "dhcp", section: "lan", map: [
            "ra": backup.dhcpLanRA,
            "dhcpv6": backup.dhcpLanDHCPv6,
            "ndp": backup.dhcpLanNDP
        ])
        if !backup.dnsmasqSection.isEmpty {
            try await restoreUciSection(config: "dhcp", section: backup.dnsmasqSection, map: [
                "filter_aaaa": backup.dnsmasqFilterAAAA
            ])
        }
        _ = try await ubusCall(object: "uci", method: "commit", params: ["config": "dhcp"])

        try await restoreUciSection(config: "openclash", section: "config", map: [
            "filter_aaaa_dns": backup.ocFilterAAAA,
            "china_ip_route": backup.ocChinaIP,
            "enable_meta_sniffer": backup.ocSniffer,
            "enable_meta_sniffer_pure_ip": backup.ocSnifferPureIP,
            "enable_tcp_concurrent": backup.ocTcpConcurrent,
            "enable_unified_delay": backup.ocUnifiedDelay,
            "auto_update": backup.ocAutoUpdate,
            "auto_update_time": backup.ocAutoUpdateTime
        ])
        _ = try await ubusCall(object: "uci", method: "commit", params: ["config": "openclash"])

        _ = await clearOpenClashChangeMarker()
        _ = try? await ubusCall(object: "rc", method: "init", params: ["name": "odhcpd", "action": "restart"])
        _ = try? await ubusCall(object: "rc", method: "init", params: ["name": "dnsmasq", "action": "restart"])
        if openClashRunning {
            try? await restartOpenClashViaLuCI()
        }
    }

    func rebootViaSystem() async throws {
        _ = try await ubusCall(object: "system", method: "reboot")
    }

    // MARK: - Device Actions

    func runKeyAction(_ action: String) async throws {
        let res = try await ubusCall(object: "f50pro-keys", method: "run_action", params: ["action": action])
        if let ok = res["ok"] as? Int, ok == 0 {
            throw F50APIError.rpcFailure(code: 0, message: res["error"] as? String ?? "操作失败")
        }
    }

    /// Standard OpenClash LuCI start/stop action for non-F50 Pro OpenWrt routers.
    func toggleOpenClashViaLuCI(enable: Bool) async throws {
        if enable { _ = await clearOpenClashChangeMarker() }
        let cookie = try await ensureLuCICookie()
        guard let actURL = URL(string: "http://\(host)/cgi-bin/luci/admin/services/openclash/action") else {
            throw F50APIError.invalidHost
        }
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "action", value: enable ? "start" : "stop")
        ]
        var req = URLRequest(url: actURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        req.httpBody = (form.percentEncodedQuery ?? "").data(using: .utf8)
        req.timeoutInterval = 20
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw F50APIError.httpFailure(http.statusCode, String(data: data, encoding: .utf8) ?? "切换 OpenClash 失败")
        }
    }

    func previewLED(wifi: LEDColor, wifiEffect: LEDEffect = .solid, net: LEDColor, netEffect: LEDEffect = .solid, duration: Int = 4) async throws {
        _ = try await ubusCall(object: "f50pro-keys", method: "preview_led", params: [
            "wifi_color": wifi.rawValue,
            "wifi_effect": wifiEffect.rawValue,
            "net_color": net.rawValue,
            "net_effect": netEffect.rawValue,
            "name": "iOS App 灯效测试",
            "duration": duration
        ])
    }

    func probeSims() async throws {
        _ = try await ubusCall(object: "f50pro-repeater", method: "probe_sims")
    }

    func resetModem(slot: String = "1") async throws {
        _ = try await ubusCall(object: "mu300dash", method: "act", params: [
            "op": "modem-reset",
            "arg": "",
            "slot": slot
        ])
    }

    func switchSimCard(_ cardId: Int) async throws {
        let res = try await ubusCall(object: "mu300dash", method: "data_sim_set", params: [
            "target": "f50pro-card-\(cardId)"
        ])
        if let ok = res["ok"] as? Int, ok == 0 {
            let err = res["error"] as? String ?? "切卡失败"
            throw F50APIError.rpcFailure(code: 0, message: err)
        }
    }

    // MARK: - Wi-Fi Repeater & Hotspot

    func scanWiFi() async throws -> [ScannedWiFi] {
        let res = try await ubusCall(object: "f50pro-repeater", method: "scan")
        let list = (res["list"] as? [[String: Any]]) ?? (res["results"] as? [[String: Any]]) ?? []
        return list.compactMap { item in
            let ssid = (item["ssid"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ssid.isEmpty else { return nil }
            return ScannedWiFi(
                ssid: ssid,
                bssid: item["bssid"] as? String ?? "",
                signal: intVal(item["signal"], fallback: -70),
                channel: intVal(item["channel"], fallback: 6),
                band: item["band"] as? String ?? (intVal(item["channel"]) > 14 ? "5g" : "2g"),
                encryption: item["encryption"] as? String ?? "psk2"
            )
        }
        .sorted { $0.signal > $1.signal }
    }

    func connectRepeater(ssid: String, key: String, encryption: String, band: String, channel: Int) async throws {
        let res = try await ubusCall(object: "f50pro-repeater", method: "connect", params: [
            "ssid": ssid,
            "key": key,
            "encryption": encryption.isEmpty ? "psk2" : encryption,
            "band": band,
            "channel": "\(channel)"
        ])
        if let ok = res["ok"] as? Int, ok == 0 {
            throw F50APIError.rpcFailure(code: 0, message: res["error"] as? String ?? "连接中继失败")
        }
    }

    func disconnectRepeater(apBand: String = "5g") async throws {
        _ = try await ubusCall(object: "f50pro-repeater", method: "disconnect", params: ["ap_band": apBand])
    }

    func setRouteMode(_ mode: RouteMode) async throws {
        let res = try await ubusCall(object: "f50pro-repeater", method: "route_mode", params: ["mode": mode.rawValue])
        if let ok = res["ok"] as? Int, ok == 0 {
            throw F50APIError.rpcFailure(code: 0, message: res["error"] as? String ?? "切换出口模式失败")
        }
    }

    func updateHotspot(ssid: String, password: String) async throws {
        let res = try await ubusCall(object: "f50pro-repeater", method: "ap_config", params: [
            "ssid": ssid,
            "key": password,
            "encryption": password.isEmpty ? "none" : "psk2"
        ])
        if let ok = res["ok"] as? Int, ok == 0 {
            throw F50APIError.rpcFailure(code: 0, message: res["error"] as? String ?? "修改热点失败")
        }
    }

    // MARK: - SMS Center

    struct SMSPage: Sendable {
        public let messages: [SMSMessage]
        public let page: Int
        public let pages: Int
        public let total: Int
    }

    func fetchSMS(slot: String = "1", page: Int = 1) async throws -> [SMSMessage] {
        try await fetchSMSPage(slot: slot, page: page).messages
    }

    /// `mu300dash.sms_list` rows on current firmware are
    /// `{id, slot, iccid, status, dir, source, peer, time, preview}` (preview = first ~44 bytes);
    /// older/other adapters used `{sender|num|from, text|body|content, date|time, unread}`. Accept both.
    func fetchSMSPage(slot: String = "1", page: Int = 1) async throws -> SMSPage {
        let res = try await ubusCall(object: "mu300dash", method: "sms_list", params: ["page": "\(page)", "slot": slot])
        let msgs = res["msgs"] as? [[String: Any]] ?? []
        let list = msgs.map { m -> SMSMessage in
            let idVal = m["id"].map { "\($0)" } ?? UUID().uuidString
            let fullText = m["text"] as? String ?? m["body"] as? String ?? m["content"] as? String
            let preview = m["preview"] as? String
            let status = (m["status"] as? String ?? "").lowercased()
            // `mu300dash` lists `peer`; treat "?" / "" as unknown so the UI shows 未知号码 rather than "?".
            let peer = (m["peer"] as? String).flatMap { $0.isEmpty || $0 == "?" ? nil : $0 }
            let unreadFlag = (m["unread"] as? Bool)
                ?? ((m["unread"] as? String).flatMap { Int($0) }.map { $0 == 1 })
                ?? (status == "unread" || status == "rec unread")
            return SMSMessage(
                id: idVal,
                sender: m["sender"] as? String ?? m["num"] as? String ?? m["from"] as? String ?? peer ?? "未知号码",
                body: fullText ?? preview ?? "",
                dateText: m["date"] as? String ?? m["time"] as? String ?? "",
                unread: unreadFlag,
                isPreview: fullText == nil && preview != nil,
                direction: (m["dir"] as? String).flatMap { $0.isEmpty ? nil : $0.lowercased() }
            )
        }
        return SMSPage(
            messages: list,
            page: intVal(res["page"], fallback: page),
            pages: max(1, intVal(res["pages"], fallback: 1)),
            total: intVal(res["total"])
        )
    }

    /// Full message text via `mu300dash.sms_show` → `{ok: 1, text: "..."}`.
    /// `text` is the raw `mu300-sms show` dump: header lines (id/direction/status/from/time/…),
    /// a `---` separator, then the body. Only the body is returned; the raw dump is kept in `raw`.
    func fetchSMSBody(id: String, slot: String = "1") async throws -> (body: String, raw: String) {
        let res = try await ubusCall(object: "mu300dash", method: "sms_show", params: ["id": id, "slot": slot])
        // Current builds answer `{ok: 1, text: "<dump>"}`; older builds answered `ok: 0` with the same dump in
        // `error` for already-read messages — accept both, but never show a real error message as the body.
        let errorText = res["error"] as? String
        let dump: String
        if let text = res["text"] as? String, !text.isEmpty {
            dump = text
        } else if intVal(res["ok"]) != 1, let errorText, errorText.contains("\n---") {
            dump = errorText
        } else {
            throw F50APIError.rpcFailure(code: 0, message: errorText ?? "读取短信全文失败")
        }
        return (Self.messageBody(fromShowDump: dump), dump)
    }

    /// Extracts the user-visible body from a `mu300-sms show` dump (text after the `---` line).
    static func messageBody(fromShowDump text: String) -> String {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if let sep = lines.firstIndex(of: "---") {
            let body = lines[(sep + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty { return body }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Tailscale (ubus `tailscale` from luci-app-tailscale-community)

    /// `tailscale.get_status` → { status: "running"|"logout"|"stopped"|"", version, TUNMode, health[], ipv4, ipv6,
    /// domain_name, peers: { <id>: { ip, hostname, ostype, online, linkadress, lastseen, exit_node, exit_node_option, tx, rx } } }
    func fetchTailscaleStatus() async throws -> TailscaleStatus {
        let res = try await ubusCall(object: "tailscale", method: "get_status", params: [:])
        var st = TailscaleStatus(checked: true, available: true)
        st.backendState = (res["status"] as? String ?? "").lowercased()
        st.version = res["version"] as? String ?? ""
        st.tun = (res["TUNMode"] as? Bool) ?? true
        let running = st.backendState == "running"
        let ip4 = res["ipv4"] as? String ?? ""
        st.ipv4 = running && ip4 != "No IP assigned" ? ip4 : ""
        st.ipv6 = running ? ((res["ipv6"] as? String) ?? "") : ""
        st.tailnet = running ? ((res["domain_name"] as? String) ?? "") : ""
        st.health = (res["health"] as? [Any])?.map { "\($0)" }.filter { !$0.isEmpty } ?? []
        let rawPeers = res["peers"] as? [String: Any] ?? [:]
        st.peers = rawPeers.values.compactMap { raw -> TailscalePeer? in
            guard let p = raw as? [String: Any] else { return nil }
            let ips = ((p["ip"] as? String) ?? "").replacingOccurrences(of: "<br>", with: ", ").replacingOccurrences(of: "<br/>", with: ", ")
            return TailscalePeer(
                id: (p["hostname"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? ips,
                name: (p["hostname"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "未命名节点",
                ips: ips,
                online: (p["online"] as? Bool) ?? false,
                link: (p["linkadress"] as? String) ?? "",
                os: (p["ostype"] as? String) ?? "",
                isExitNode: (p["exit_node"] as? Bool) ?? false,
                canBeExitNode: (p["exit_node_option"] as? Bool) ?? false,
                lastSeen: (p["lastseen"] as? String) ?? "",
                rxBytes: intVal(p["rx"]),
                txBytes: intVal(p["tx"])
            )
        }.sorted { ($0.online ? 0 : 1, $0.name) < ($1.online ? 0 : 1, $1.name) }
        if let cfg = try? await ubusCall(object: "tailscale", method: "get_settings", params: [:]) {
            if let routes = cfg["advertise_routes"] as? [Any] { st.advertisedRoutes = routes.map { "\($0)" } }
            st.exitNode = (cfg["exit_node"] as? String) ?? ""
        }
        return st
    }

    /// Runs `tailscale login` on the device (via `tailscale.do_login`) and returns the authorization URL.
    func startTailscaleLogin() async throws -> String {
        let res = try await ubusCall(object: "tailscale", method: "do_login", params: ["form_data": [String: Any]()])
        if let url = res["url"] as? String, !url.isEmpty { return url }
        throw F50APIError.rpcFailure(code: 0, message: res["error"] as? String ?? "未获取到授权链接")
    }

    func logoutTailscale() async throws {
        _ = try await ubusCall(object: "tailscale", method: "do_logout", params: [:])
    }

    // MARK: - Remembered uplink Wi-Fi profiles (ubus `f50pro-wifi-profiles`, scripts/wifi-profiles module)

    /// `status` → { auto_select, route_mode, sta{ssid,connected}, active_profile, profiles[], agent{running,last_switch,backoff}, now }
    func fetchWifiProfilesStatus() async throws -> WifiProfilesStatus {
        let res = try await ubusCall(object: "f50pro-wifi-profiles", method: "status", params: [:])
        var st = WifiProfilesStatus(checked: true, available: true)
        st.autoSelect = boolVal(res["auto_select"], fallback: true)
        st.routeMode = res["route_mode"] as? String ?? ""
        if let sta = res["sta"] as? [String: Any] {
            st.staSSID = sta["ssid"] as? String ?? ""
            st.staConnected = boolVal(sta["connected"], fallback: false)
        }
        st.activeProfile = res["active_profile"] as? String ?? st.staSSID
        st.profiles = (res["profiles"] as? [Any] ?? []).compactMap { raw -> WifiProfile? in
            guard let p = raw as? [String: Any], let ssid = p["ssid"] as? String, !ssid.isEmpty else { return nil }
            return WifiProfile(
                ssid: ssid,
                name: p["name"] as? String ?? "",
                encryption: p["encryption"] as? String ?? "psk2",
                band: p["band"] as? String ?? "any",
                priority: intVal(p["priority"], fallback: 100),
                enabled: boolVal(p["enabled"], fallback: true),
                hasKey: boolVal(p["has_key"], fallback: false)
            )
        }
        if let agent = res["agent"] as? [String: Any] {
            st.agentRunning = boolVal(agent["running"], fallback: false)
            if let ls = agent["last_switch"] as? [String: Any] {
                st.lastSwitch = WifiProfileSwitchRecord(
                    ts: intVal(ls["ts"]), source: ls["source"] as? String ?? "",
                    from: ls["from"] as? String ?? "", to: ls["to"] as? String ?? "",
                    result: ls["result"] as? String ?? "", error: ls["error"] as? String ?? "")
            }
            if let backoff = agent["backoff"] as? [String: Any] {
                for (ssid, raw) in backoff {
                    if let entry = raw as? [String: Any] { st.backoffUntil[ssid] = intVal(entry["until"]) }
                }
            }
        }
        st.now = intVal(res["now"])
        return st
    }

    private func wifiProfilesCall(_ method: String, params: [String: Any] = [:], errorFallback: String) async throws -> [String: Any] {
        let res = try await ubusCall(object: "f50pro-wifi-profiles", method: method, params: params)
        if let ok = res["ok"] as? Int, ok == 0 {
            throw F50APIError.rpcFailure(code: 0, message: res["error"] as? String ?? errorFallback)
        }
        return res
    }

    /// Creates or updates a profile. Pass `key: nil` when editing to keep the password already stored on the router.
    func saveWifiProfile(ssid: String, key: String?, encryption: String, band: String, priority: Int, enabled: Bool, name: String) async throws {
        var params: [String: Any] = [
            "ssid": ssid, "encryption": encryption, "band": band,
            "priority": String(min(max(priority, 0), 9999)), "enabled": enabled, "name": name
        ]
        if let key { params["key"] = key }
        _ = try await wifiProfilesCall("save", params: params, errorFallback: "保存档案失败")
    }

    func removeWifiProfile(ssid: String) async throws {
        _ = try await wifiProfilesCall("remove", params: ["ssid": ssid], errorFallback: "删除档案失败")
    }

    /// Remembers the currently configured uplink (`wireless.wwan_sta`) as a profile.
    /// An empty `name` keeps the note of an already remembered SSID.
    func captureCurrentWifiProfile(name: String = "") async throws {
        _ = try await wifiProfilesCall("capture_current", params: name.isEmpty ? [:] : ["name": name], errorFallback: "记住当前上级失败")
    }

    /// Switches the uplink to a remembered profile (goes through `f50pro-repeater.connect`, so the 25 s fail-safe applies).
    /// Unless `force`, the router first runs a site survey: when the SSID is not visible the result is
    /// `.notVisible` so the UI can ask before dropping the uplink.
    func selectWifiProfile(ssid: String, force: Bool = false) async throws -> WifiProfileSelectOutcome {
        var params: [String: Any] = ["ssid": ssid]
        if force { params["force"] = true }
        let res = try await ubusCall(object: "f50pro-wifi-profiles", method: "select", params: params, timeout: 30)
        if (res["code"] as? String) == "not_visible" {
            return .notVisible(message: res["error"] as? String ?? "「\(ssid)」当前不在范围内")
        }
        if let ok = res["ok"] as? Int, ok == 0 {
            throw F50APIError.rpcFailure(code: 0, message: res["error"] as? String ?? "切换档案失败")
        }
        return .switching(to: res["switching_to"] as? String ?? ssid)
    }

    @discardableResult
    func setWifiProfilesAutoSelect(_ enabled: Bool) async throws -> Bool {
        let res = try await wifiProfilesCall("set_auto", params: ["enabled": enabled], errorFallback: "设置自动选网失败")
        return boolVal(res["auto_select"], fallback: enabled)
    }

    // MARK: - Admin (root) password

    /// Changes the OpenWrt root password via `luci.setPassword` — the same call LuCI's own
    /// 系统 → 管理权 page makes. The current password is verified first with a throw-away
    /// `session.login`; on success the client switches to the new password so the live session
    /// keeps working without a re-login.
    func changeRouterPassword(current: String, newPassword: String) async throws {
        let probePayload: [String: Any] = [
            "jsonrpc": "2.0", "id": nextID(), "method": "call",
            "params": ["00000000000000000000000000000000", "session", "login", ["username": username, "password": current]]
        ]
        let probe = try await postJSON(url: try ubusURL(), body: probePayload)
        guard let pr = probe["result"] as? [Any], let code = pr.first as? Int, code == 0 else {
            throw F50APIError.rpcFailure(code: 0, message: "当前密码不正确")
        }
        let probeBody: [String: Any]? = (pr.count > 1) ? (pr[1] as? [String: Any]) : nil
        if let sid = probeBody?["ubus_rpc_session"] as? String {
            let destroy: [String: Any] = ["jsonrpc": "2.0", "id": nextID(), "method": "call", "params": [sid, "session", "destroy", [String: Any]()]]
            _ = try? await postJSON(url: try ubusURL(), body: destroy)
        }
        let res = try await ubusCall(object: "luci", method: "setPassword", params: ["username": username, "password": newPassword])
        if let ok = res["ok"] as? Bool, !ok { throw F50APIError.rpcFailure(code: 0, message: res["error"] as? String ?? "修改失败") }
        if let ok = res["ok"] as? Int, ok == 0 { throw F50APIError.rpcFailure(code: 0, message: res["error"] as? String ?? "修改失败") }
        if let err = res["error"] as? String, !err.isEmpty { throw F50APIError.rpcFailure(code: 0, message: err) }
        password = newPassword
    }

    private func boolVal(_ any: Any?, fallback: Bool) -> Bool {
        if let b = any as? Bool { return b }
        if let n = any as? NSNumber { return n.boolValue }
        if let s = any as? String {
            switch s.lowercased() {
            case "1", "true", "on", "yes": return true
            case "0", "false", "off", "no", "": return false
            default: break
            }
        }
        return fallback
    }

    func syncSMS(slot: String = "1") async throws {
        _ = try await ubusCall(object: "mu300dash", method: "sms_sync", params: ["slot": slot])
    }

    func sendSMS(number: String, text: String, slot: String = "1") async throws {
        let res = try await ubusCall(object: "mu300dash", method: "sms_send", params: [
            "num": number,
            "text": text,
            "channel": "cellular",
            "slot": slot
        ])
        if let ok = res["ok"] as? Int, ok == 0 {
            throw F50APIError.rpcFailure(code: 0, message: res["error"] as? String ?? "发送短信失败")
        }
    }

    func deleteSMS(id: String, slot: String = "1") async throws {
        _ = try await ubusCall(object: "mu300dash", method: "sms_delete", params: ["id": id, "sim": slot, "slot": slot])
    }

    // MARK: - Addons & Online Firmware Update (f50pro-addons & f50pro-sysupgrade)

    func fetchAddons() async throws -> [AddonItem] {
        let res = try await ubusCall(object: "f50pro-addons", method: "status")
        let enabledSet = Set(res["enabled_list"] as? [String] ?? [])
        let list = res["addons"] as? [[String: Any]] ?? []
        return list.map { item in
            let id = item["id"] as? String ?? UUID().uuidString
            return AddonItem(
                id: id,
                name: item["name"] as? String ?? id,
                version: item["version"] as? String ?? "",
                description: item["description"] as? String ?? "",
                category: item["category"] as? String ?? "ext",
                enabled: enabledSet.contains(id) || (item["enabled"] as? Bool == true),
                protectedUI: item["protected_ui"] as? Bool ?? false
            )
        }
    }

    func setAddonEnabled(id: String, enabled: Bool) async throws {
        let method = enabled ? "enable" : "disable"
        let res = try await ubusCall(object: "f50pro-addons", method: method, params: ["id": id])
        if let ok = res["ok"] as? Int, ok == 0 {
            throw F50APIError.rpcFailure(code: 0, message: res["error"] as? String ?? "扩展操作失败")
        }
    }

    func fetchFirmwareStatus() async throws -> FirmwareInfo {
        let res = try await ubusCall(object: "f50pro-sysupgrade", method: "status")
        var info = FirmwareInfo()
        if let running = res["running"] as? [String: Any] {
            info.openwrtVersion = running["openwrt_version"] as? String ?? info.openwrtVersion
            info.imageVersion = running["image_version"] as? String ?? info.imageVersion
            info.kernel = running["kernel"] as? String ?? info.kernel
        }
        if let rootfs = res["rootfs"] as? [String: Any] {
            info.diskFreeMB = intVal(rootfs["disk_free_kb"], fallback: 1711500) / 1024
        }
        return info
    }

    func checkFirmwareReleases() async throws -> (latest: String?, hasUpdate: Bool) {
        let res = try await ubusCall(object: "f50pro-sysupgrade", method: "check_releases")
        let latest = res["latest_version"] as? String ?? res["latest"] as? String ?? (res["releases"] as? [[String: Any]])?.first?["version"] as? String
        let hasUp = (res["update_available"] as? Bool) ?? (res["has_update"] as? Bool) ?? false
        return (latest, hasUp)
    }

    func restartOpenClashViaLuCI() async throws {
        _ = await clearOpenClashChangeMarker()
        let cookie = try await ensureLuCICookie()
        guard let actURL = URL(string: "http://\(host)/cgi-bin/luci/admin/services/openclash/action") else {
            throw F50APIError.invalidHost
        }
        var form = URLComponents()
        form.queryItems = [URLQueryItem(name: "action", value: "restart")]
        var req = URLRequest(url: actURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        req.httpBody = (form.percentEncodedQuery ?? "").data(using: .utf8)
        req.timeoutInterval = 25
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw F50APIError.httpFailure(http.statusCode, String(data: data, encoding: .utf8) ?? "重启 OpenClash 失败")
        }
    }

    // MARK: - LuCI Session Auth + Official OpenClash Config Upload & Subscription API

    private let noRedirectDelegate = NoRedirectSessionDelegate()

    private lazy var noRedirectSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 10
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg, delegate: noRedirectDelegate, delegateQueue: nil)
    }()

    func fetchLuCISessionCookies() async throws -> [HTTPCookie] {
        guard let url = URL(string: "http://\(host)/cgi-bin/luci/") else { throw F50APIError.invalidHost }
        var comps = URLComponents()
        comps.queryItems = [
            URLQueryItem(name: "luci_username", value: username),
            URLQueryItem(name: "luci_password", value: password)
        ]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = (comps.percentEncodedQuery ?? "").data(using: .utf8)

        let (_, response) = try await noRedirectSession.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw F50APIError.malformedResponse
        }
        var headerStrings: [String: String] = [:]
        for (k, v) in http.allHeaderFields {
            headerStrings["\(k)"] = "\(v)"
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headerStrings, for: url)
        let authCookies = cookies.filter { $0.name.hasPrefix("sysauth") }
        if let auth = authCookies.first {
            self.luciCookie = "\(auth.name)=\(auth.value)"
            return authCookies
        }
        if let stored = noRedirectSession.configuration.httpCookieStorage?.cookies(for: url) {
            let found = stored.filter { $0.name.hasPrefix("sysauth") }
            if let auth = found.first {
                self.luciCookie = "\(auth.name)=\(auth.value)"
                return found
            }
        }
        throw F50APIError.unauthorized
    }

    private func ensureLuCICookie() async throws -> String {
        if let cookie = luciCookie, !cookie.isEmpty { return cookie }
        let cookies = try await fetchLuCISessionCookies()
        if let auth = cookies.first(where: { $0.name.hasPrefix("sysauth") }) {
            let header = "\(auth.name)=\(auth.value)"
            self.luciCookie = header
            return header
        }
        throw F50APIError.unauthorized
    }

    private func sanitizeConfigFilename(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ".yaml", with: "")
            .replacingOccurrences(of: ".yml", with: "")
            .unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "_" }
        let base = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        let finalBase = base.isEmpty ? "imported-mobile" : String(base.prefix(36))
        return "\(finalBase).yaml"
    }

    func uploadAndActivateOpenClashConfig(name: String, yaml: String) async throws -> String {
        _ = await clearOpenClashChangeMarker()
        let cookie = try await ensureLuCICookie()
        let filename = sanitizeConfigFilename(name)

        // 1. Upload YAML via official OpenClash LuCI multipart endpoint
        guard let uploadURL = URL(string: "http://\(host)/cgi-bin/luci/admin/services/openclash/upload_config") else {
            throw F50APIError.invalidHost
        }
        let boundary = "Boundary-F50Pro-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".utf8))
        body.append(Data("Content-Type: application/x-yaml\r\n\r\n".utf8))
        body.append(Data(yaml.utf8))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var uploadReq = URLRequest(url: uploadURL)
        uploadReq.httpMethod = "POST"
        uploadReq.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        uploadReq.setValue(cookie, forHTTPHeaderField: "Cookie")
        uploadReq.httpBody = body
        uploadReq.timeoutInterval = 20

        let (upData, upResp) = try await session.data(for: uploadReq)
        if let http = upResp as? HTTPURLResponse {
            if http.statusCode == 403 {
                self.luciCookie = nil
                throw F50APIError.unauthorized
            }
            if !(200...299).contains(http.statusCode) {
                throw F50APIError.httpFailure(http.statusCode, String(data: upData, encoding: .utf8) ?? "上传失败")
            }
        }
        if let obj = try? JSONSerialization.jsonObject(with: upData) as? [String: Any],
           (obj["status"] as? String) == "error" {
            throw F50APIError.rpcFailure(code: 0, message: obj["message"] as? String ?? "保存配置失败")
        }

        // 2. Switch active config & restart OpenClash via official action endpoint
        guard let actURL = URL(string: "http://\(host)/cgi-bin/luci/admin/services/openclash/action") else {
            throw F50APIError.invalidHost
        }
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "action", value: "restart"),
            URLQueryItem(name: "config_file", value: filename)
        ]
        var actReq = URLRequest(url: actURL)
        actReq.httpMethod = "POST"
        actReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        actReq.setValue(cookie, forHTTPHeaderField: "Cookie")
        actReq.httpBody = (form.percentEncodedQuery ?? "").data(using: .utf8)
        actReq.timeoutInterval = 25

        let (actData, actResp) = try await session.data(for: actReq)
        if let http = actResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw F50APIError.httpFailure(http.statusCode, String(data: actData, encoding: .utf8) ?? "重启 OpenClash 失败")
        }
        return filename
    }

    func addSubscription(name: String, url: String) async throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanName.isEmpty ? "默认订阅" : cleanName

        let cookie = try await ensureLuCICookie()
        guard let addURL = URL(string: "http://\(host)/cgi-bin/luci/admin/services/openclash/add_subscription") else {
            throw F50APIError.invalidHost
        }
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "name", value: finalName),
            URLQueryItem(name: "address", value: cleanURL),
            URLQueryItem(name: "sub_ua", value: "clash.meta")
        ]
        var req = URLRequest(url: addURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        req.httpBody = (form.percentEncodedQuery ?? "").data(using: .utf8)

        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw F50APIError.httpFailure(http.statusCode, String(data: data, encoding: .utf8) ?? "添加订阅失败")
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           (obj["status"] as? String) == "error" {
            throw F50APIError.rpcFailure(code: 0, message: obj["message"] as? String ?? "添加订阅失败")
        }

        try? await triggerSubscriptionUpdate(filename: finalName)
    }

    func deleteSubscription(sectionId: String) async throws {
        _ = try await ubusCall(object: "uci", method: "delete", params: [
            "config": "openclash",
            "section": sectionId
        ])
        _ = try await ubusCall(object: "uci", method: "commit", params: ["config": "openclash"])
    }

    func triggerSubscriptionUpdate(filename: String = "") async throws {
        _ = await clearOpenClashChangeMarker()
        let cookie = try await ensureLuCICookie()
        guard let updURL = URL(string: "http://\(host)/cgi-bin/luci/admin/services/openclash/update_config") else {
            throw F50APIError.invalidHost
        }
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "filename", value: filename.isEmpty ? "config" : filename)
        ]
        var req = URLRequest(url: updURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        req.httpBody = (form.percentEncodedQuery ?? "").data(using: .utf8)
        req.timeoutInterval = 30
        _ = try await session.data(for: req)
    }

    func fetchMihomoProxies(port: Int, secret: String) async throws -> (groups: [ProxyGroup], nodes: [String: ProxyNode], mode: ProxyMode, version: String) {
        let base = "http://\(host):\(port)"
        async let verBox = try? mihomoJSONBox(urlString: "\(base)/version", method: "GET", secret: secret)
        async let cfgBox = try? mihomoJSONBox(urlString: "\(base)/configs", method: "GET", secret: secret)
        let proxiesDict = try await mihomoJSON(urlString: "\(base)/proxies", method: "GET", secret: secret)

        let version = (await verBox)?.dict["version"] as? String ?? "Mihomo"
        let modeRaw = ((await cfgBox)?.dict["mode"] as? String ?? "rule").lowercased()
        let mode = ProxyMode(rawValue: modeRaw) ?? .rule

        let map = proxiesDict["proxies"] as? [String: Any] ?? [:]
        var groups: [ProxyGroup] = []
        var nodes: [String: ProxyNode] = [:]

        for (name, raw) in map {
            guard let item = raw as? [String: Any] else { continue }
            let type = item["type"] as? String ?? ""
            var latestDelay: Int?
            if let hist = item["history"] as? [[String: Any]], let last = hist.last {
                latestDelay = last["delay"] as? Int
            }
            nodes[name] = ProxyNode(name: name, type: type, delayMs: latestDelay)

            if let all = item["all"] as? [String], !all.isEmpty,
               ["Selector", "URLTest", "Fallback", "LoadBalance"].contains(type),
               name != "GLOBAL" {
                groups.append(ProxyGroup(
                    name: name,
                    type: type,
                    now: item["now"] as? String ?? all.first ?? "",
                    all: all
                ))
            }
        }

        // Keep Selector groups first
        groups.sort { a, b in
            if a.type == "Selector" && b.type != "Selector" { return true }
            if a.type != "Selector" && b.type == "Selector" { return false }
            return a.name < b.name
        }
        return (groups, nodes, mode, version)
    }

    func selectProxy(group: String, node: String, port: Int, secret: String) async throws {
        guard let encoded = group.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return }
        _ = try await mihomoJSON(
            urlString: "http://\(host):\(port)/proxies/\(encoded)",
            method: "PUT",
            secret: secret,
            body: ["name": node]
        )
    }

    func setMihomoMode(_ mode: ProxyMode, port: Int, secret: String) async throws {
        _ = try await mihomoJSON(
            urlString: "http://\(host):\(port)/configs",
            method: "PATCH",
            secret: secret,
            body: ["mode": mode.rawValue]
        )
    }

    func testGroupDelay(group: String, port: Int, secret: String, testURL: String = "http://www.gstatic.com/generate_204") async throws -> [String: Int] {
        guard let encodedGroup = group.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return [:] }
        var comps = URLComponents()
        comps.scheme = "http"
        comps.host = host
        comps.port = port
        comps.percentEncodedPath = "/group/\(encodedGroup)/delay"
        comps.queryItems = [
            URLQueryItem(name: "timeout", value: "5000"),
            URLQueryItem(name: "url", value: testURL)
        ]
        guard let urlStr = comps.string else { return [:] }
        let res = try await mihomoJSON(urlString: urlStr, method: "GET", secret: secret)
        var delays: [String: Int] = [:]
        for (k, v) in res {
            if let d = v as? Int { delays[k] = d }
        }
        return delays
    }

    func testProxyDelay(proxy: String, port: Int, secret: String, testURL: String) async throws -> Int {
        guard let encodedProxy = proxy.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return 0 }
        var comps = URLComponents()
        comps.scheme = "http"
        comps.host = host
        comps.port = port
        comps.percentEncodedPath = "/proxies/\(encodedProxy)/delay"
        comps.queryItems = [
            URLQueryItem(name: "timeout", value: "5000"),
            URLQueryItem(name: "url", value: testURL)
        ]
        guard let urlStr = comps.string else { return 0 }
        let res = try await mihomoJSON(urlString: urlStr, method: "GET", secret: secret)
        return res["delay"] as? Int ?? 0
    }

    func fetchSubscriptionQuota(urlString: String) async -> SubscriptionQuota? {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        for method in ["HEAD", "GET"] {
            var req = URLRequest(url: url)
            req.httpMethod = method
            req.timeoutInterval = 8
            req.setValue("clash.meta", forHTTPHeaderField: "User-Agent")
            if let (_, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse {
                for (k, v) in http.allHeaderFields {
                    if "\(k)".lowercased() == "subscription-userinfo",
                       let parsed = SubscriptionQuota.parse(header: "\(v)") {
                        return parsed
                    }
                }
            }
        }
        return nil
    }

    // MARK: - HTTP Helpers

    private func nextID() -> Int {
        rpcCounter += 1
        return rpcCounter
    }

    private func postJSON(url: URL, body: [String: Any], fast: Bool = false, timeout: TimeInterval? = nil) async throws -> [String: Any] {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        if fast {
            req.timeoutInterval = 2.5
        } else if let timeout {
            // Long rpcd calls (e.g. a select that runs a site survey first) outlive the 12 s resource
            // cap of `session`; URLSession.shared only applies the per-request interval we set here.
            req.timeoutInterval = timeout
        }

        let activeSession = fast ? pollSession : (timeout != nil ? URLSession.shared : session)
        let (data, response) = try await activeSession.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw F50APIError.malformedResponse }
        guard (200...299).contains(http.statusCode) else {
            throw F50APIError.httpFailure(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw F50APIError.malformedResponse
        }
        return json
    }

    private func mihomoJSON(urlString: String, method: String, secret: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        guard let url = URL(string: urlString) else { throw F50APIError.invalidHost }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if !secret.isEmpty {
            req.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw F50APIError.malformedResponse }
        guard (200...299).contains(http.statusCode) else {
            throw F50APIError.httpFailure(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        if data.isEmpty { return [:] }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private func intVal(_ any: Any?, fallback: Int = 0) -> Int {
        if let i = any as? Int { return i }
        if let d = any as? Double { return Int(d) }
        if let s = any as? String, let i = Int(s) { return i }
        return fallback
    }

    private func int64Val(_ any: Any?, fallback: Int64 = 0) -> Int64 {
        if let i = any as? Int64 { return i }
        if let i = any as? Int { return Int64(i) }
        if let d = any as? Double { return Int64(d) }
        if let s = any as? String, let i = Int64(s) { return i }
        return fallback
    }

    private func doubleVal(_ any: Any?, fallback: Double = 0) -> Double {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let s = any as? String, let d = Double(s) { return d }
        return fallback
    }
}
