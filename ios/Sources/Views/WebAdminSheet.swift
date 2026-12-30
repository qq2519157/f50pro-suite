import SwiftUI
import WebKit

// MARK: - One-Tap Auto-Login Web Admin Console (OpenWrt LuCI + MetaCubeXD)

enum WebAdminPortal: String, CaseIterable, Identifiable {
    case luci
    case metacubexd

    var id: String { rawValue }

    var title: String {
        switch self {
        case .luci: return "OpenWrt 后台"
        case .metacubexd: return "OpenClash 面板"
        }
    }
}

struct WebAdminSheet: View {
    @Bindable var store: F50Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var portal: WebAdminPortal
    @State private var controller = WebAdminController()
    @State private var isPreparingAuth = true
    @State private var authNote: String? = nil

    init(store: F50Store, initialPortal: WebAdminPortal = .luci) {
        self.store = store
        self._portal = State(initialValue: initialPortal)
    }

    private var targetURL: URL? {
        let host = store.routerHost.trimmingCharacters(in: .whitespacesAndNewlines)
        switch portal {
        case .luci:
            return URL(string: "http://\(host)/cgi-bin/luci/")
        case .metacubexd:
            var comps = URLComponents()
            comps.scheme = "http"
            comps.host = host
            comps.port = store.snapshot.mihomoPort
            comps.path = "/ui/metacubexd/"
            var items = [
                URLQueryItem(name: "hostname", value: host),
                URLQueryItem(name: "port", value: "\(store.snapshot.mihomoPort)")
            ]
            if !store.snapshot.mihomoSecret.isEmpty {
                items.append(URLQueryItem(name: "secret", value: store.snapshot.mihomoSecret))
            }
            comps.queryItems = items
            return comps.url
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Portal Switcher + Live Load Progress
                VStack(spacing: 8) {
                    Picker("网页入口", selection: $portal) {
                        ForEach(WebAdminPortal.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 14)

                    if let note = authNote {
                        HStack(spacing: 6) {
                            Image(systemName: "info.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                            Text(note)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                    }

                    if isPreparingAuth || controller.isLoading {
                        ProgressView(value: isPreparingAuth ? 0.25 : max(0.12, controller.progress))
                            .tint(.accentColor)
                    } else {
                        Divider().opacity(0.45)
                    }
                }
                .padding(.top, 8)
                .background(Color(uiColor: .systemBackground))

                // Embedded Native WKWebView
                ZStack {
                    Color(uiColor: .systemGroupedBackground)
                        .ignoresSafeArea(edges: .bottom)

                    RouterWebView(controller: controller)
                        .ignoresSafeArea(edges: .bottom)

                    if store.connectionState == .demoMode && controller.loadError != nil {
                        VStack(spacing: 12) {
                            Image(systemName: "sparkles")
                                .font(.title)
                                .foregroundStyle(.cyan)
                            Text("当前处于离线演示模式")
                                .font(.headline.weight(.bold))
                            Text("网页端后台需要手机先连上真实路由器热点（\(store.routerHost)）并完成扫码或密码连接。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("去连接真实路由器") {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                    store.showConnectSheet = true
                                }
                            }
                            .nativeGlassButton(prominent: true)
                        }
                        .padding(22)
                        .liquidGlassRounded(22)
                        .padding(24)
                    } else if isPreparingAuth {
                        VStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.regular)
                            Text("正在免密登录 \(store.routerHost)...")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .liquidGlassRounded(18)
                    }

                    if store.connectionState != .demoMode, let err = controller.loadError {
                        VStack(spacing: 12) {
                            Image(systemName: "wifi.exclamationmark")
                                .font(.title)
                                .foregroundStyle(.orange)
                            Text("打不开网页后台")
                                .font(.headline.weight(.bold))
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Text("请确认手机当前连着 F50 Pro Wi-Fi（\(store.routerHost)）")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                Button("重新加载") {
                                    Task { await loadSelectedPortal(forceAuth: true) }
                                }
                                .nativeGlassButton(prominent: true)

                                if let url = targetURL {
                                    Button("Safari 打开") {
                                        openURL(url)
                                    }
                                    .nativeGlassButton()
                                }
                            }
                        }
                        .padding(22)
                        .liquidGlassRounded(22)
                        .padding(24)
                    }
                }
            }
            .navigationTitle(controller.pageTitle.isEmpty ? "\(portal.title) · \(store.routerHost)" : controller.pageTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        controller.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(!controller.canGoBack)

                    Button {
                        controller.goForward()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!controller.canGoForward)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            Task { await loadSelectedPortal(forceAuth: true) }
                        } label: {
                            Label("免密刷新当前页", systemImage: "arrow.clockwise")
                        }

                        if !store.routerPassword.isEmpty {
                            Button {
                                UIPasteboard.general.string = store.routerPassword
                                store.hapticSuccessTrigger += 1
                                store.showToast("已复制 OpenWrt root 密码")
                            } label: {
                                Label("复制 root 密码", systemImage: "key.fill")
                            }
                        }

                        if let url = controller.currentURL ?? targetURL {
                            Button {
                                openURL(url)
                            } label: {
                                Label("在 Safari 中打开", systemImage: "safari")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }

                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .task {
            await loadSelectedPortal(forceAuth: true)
        }
        .onChange(of: portal) { _, _ in
            store.hapticSelectionTrigger += 1
            Task { await loadSelectedPortal(forceAuth: portal == .luci) }
        }
        .presentationDetents([.large])
        .presentationCornerRadius(24)
    }

    private func loadSelectedPortal(forceAuth: Bool) async {
        guard let url = targetURL else { return }
        authNote = nil
        controller.loadError = nil

        if portal == .luci && forceAuth && !store.routerPassword.isEmpty {
            isPreparingAuth = true
            let cookies = await store.fetchLuCIWebCookies()
            if !cookies.isEmpty {
                await controller.injectCookies(cookies)
            } else {
                authNote = "未自动拿到免密会话（可能未连热点或密码已变更），可直接手动输入密码或点右上角复制密码。"
            }
            isPreparingAuth = false
        } else {
            isPreparingAuth = false
        }
        controller.load(url: url)
    }
}

// MARK: - Observable WKWebView Controller

@MainActor
@Observable
final class WebAdminController {
    var isLoading: Bool = false
    var progress: Double = 0
    var canGoBack: Bool = false
    var canGoForward: Bool = false
    var pageTitle: String = ""
    var currentURL: URL?
    var loadError: String?

    fileprivate weak var webView: WKWebView?
    private var pendingURL: URL?
    private var pendingCookies: [HTTPCookie] = []

    func attach(_ webView: WKWebView) {
        self.webView = webView
        if !pendingCookies.isEmpty {
            let cookies = pendingCookies
            pendingCookies = []
            Task {
                await injectCookies(cookies)
                if let url = pendingURL {
                    pendingURL = nil
                    webView.load(URLRequest(url: url))
                }
            }
        } else if let url = pendingURL {
            pendingURL = nil
            webView.load(URLRequest(url: url))
        }
    }

    func injectCookies(_ cookies: [HTTPCookie]) async {
        guard let webView else {
            pendingCookies = cookies
            return
        }
        let store = webView.configuration.websiteDataStore.httpCookieStore
        for cookie in cookies {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                store.setCookie(cookie) {
                    cont.resume()
                }
            }
        }
    }

    func load(url: URL) {
        loadError = nil
        guard let webView else {
            pendingURL = url
            return
        }
        webView.load(URLRequest(url: url))
    }

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }
}

private struct RouterWebView: UIViewRepresentable {
    let controller: WebAdminController

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.allowsInlineMediaPlayback = true

        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.backgroundColor = .clear
        wv.navigationDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        wv.scrollView.contentInsetAdjustmentBehavior = .automatic
        context.coordinator.observe(wv)
        controller.attach(wv)
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let controller: WebAdminController
        private var progressObs: NSKeyValueObservation?
        private var titleObs: NSKeyValueObservation?
        private var loadingObs: NSKeyValueObservation?
        private var canBackObs: NSKeyValueObservation?
        private var canForwardObs: NSKeyValueObservation?

        init(controller: WebAdminController) {
            self.controller = controller
        }

        func observe(_ webView: WKWebView) {
            progressObs = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
                let p = change.newValue ?? 0
                Task { @MainActor [weak self] in self?.controller.progress = p }
            }
            titleObs = webView.observe(\.title, options: [.new]) { [weak self] _, change in
                let t = (change.newValue ?? nil) ?? ""
                Task { @MainActor [weak self] in self?.controller.pageTitle = t }
            }
            loadingObs = webView.observe(\.isLoading, options: [.new]) { [weak self] _, change in
                let l = change.newValue ?? false
                Task { @MainActor [weak self] in self?.controller.isLoading = l }
            }
            canBackObs = webView.observe(\.canGoBack, options: [.new]) { [weak self] _, change in
                let v = change.newValue ?? false
                Task { @MainActor [weak self] in self?.controller.canGoBack = v }
            }
            canForwardObs = webView.observe(\.canGoForward, options: [.new]) { [weak self] _, change in
                let v = change.newValue ?? false
                Task { @MainActor [weak self] in self?.controller.canGoForward = v }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            controller.currentURL = webView.url
            controller.loadError = nil
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let nsErr = error as NSError
            if nsErr.code == NSURLErrorCancelled { return }
            controller.loadError = error.localizedDescription
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let nsErr = error as NSError
            if nsErr.code == NSURLErrorCancelled { return }
            controller.loadError = error.localizedDescription
        }
    }
}
