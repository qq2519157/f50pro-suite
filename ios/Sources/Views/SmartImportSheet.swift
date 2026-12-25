import SwiftUI
import UniformTypeIdentifiers
import PhotosUI
import CoreImage
@preconcurrency import AVFoundation

// MARK: - Smart Import Sheet (从其他代理工具一键导入配置)
// Supports: Shadowrocket (小火箭), Clash Mi, Stash, Surge, Loon, Quantumult X
// Inputs: Clipboard auto-detect, Camera QR, Photo Album QR, File Picker (.yaml/.conf/.txt), System Share/Open-In

struct SmartImportSheet: View {
    @Bindable var store: F50Store
    @Environment(\.dismiss) private var dismiss

    @State private var rawInput: String = ""
    @State private var configName: String = "proxy-network"
    @State private var detectedKind: ImportedConfigKind?
    @State private var parseErrorText: String?
    @State private var importErrorText: String?

    @State private var showFilePicker = false
    @State private var showQRScanner = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var activeGuide: SourceAppGuide = .shadowrocket

    enum SourceAppGuide: String, CaseIterable, Identifiable {
        case shadowrocket = "小火箭"
        case clashStash   = "Stash / Clash"
        case surgeLoon    = "Surge / Loon / 圈X"

        var id: String { rawValue }

        var steps: [String] {
            switch self {
            case .shadowrocket:
                return [
                    "在小火箭里：长按你的订阅点「拷贝」（或点开二维码直接用本页「扫一扫」；也可复制单条/多条节点链接）",
                    "切回本 App 点「读取剪贴板」，本机自动将小火箭 Base64 / 节点转成 Mihomo 配置并写入 F50 Pro"
                ]
            case .clashStash:
                return [
                    "在 Stash / Clash Mi 里复制订阅地址，或在配置页点「共享 / 导出 YAML」",
                    "直接选「用 F50 Pro 打开」，或点本页「选配置文件」一键上传并保留原有分流规则"
                ]
            case .surgeLoon:
                return [
                    "在 Surge / Loon / 圈X 里复制订阅链接，或导出 .conf / 节点分享链接",
                    "粘贴到下方或选文件导入，App 会在本机离线解析并自动生成国内直连 + 节点测速配置"
                ]
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // 4-Way Control Center Import Sources Grid
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        importSourceTile(
                            icon: "doc.on.clipboard.fill",
                            tint: .purple,
                            title: "读取剪贴板",
                            subtitle: "自动识别订阅/节点"
                        ) {
                            readClipboard()
                        }

                        importSourceTile(
                            icon: "qrcode.viewfinder",
                            tint: .blue,
                            title: "扫二维码",
                            subtitle: "扫订阅或节点二维码"
                        ) {
                            store.hapticSelectionTrigger += 1
                            showQRScanner = true
                        }

                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            ImportSourceTileLabel(
                                icon: "photo.on.rectangle.angled",
                                tint: .cyan,
                                title: "相册二维码",
                                subtitle: "识别微信二维码截图"
                            )
                        }
                        .buttonStyle(.plain)

                        importSourceTile(
                            icon: "folder.fill",
                            tint: .orange,
                            title: "选配置文件",
                            subtitle: ".yaml / .conf / .txt"
                        ) {
                            store.hapticSelectionTrigger += 1
                            showFilePicker = true
                        }
                    }

                    // Live Detection Result Banner
                    if let detectedKind {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.seal.fill")
                                    .foregroundStyle(.green)
                                Text(detectedKind.summaryTitle)
                                    .font(.subheadline.weight(.bold))
                                Spacer()
                            }

                            if case .parsedNodes(let nodes, _) = detectedKind {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(nodes.prefix(12)) { node in
                                            Text("\(node.name) · \(node.type.uppercased())")
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Capsule().fill(Color.green.opacity(0.14)))
                                                .foregroundStyle(.primary)
                                        }
                                        if nodes.count > 12 {
                                            Text("+\(nodes.count - 12) 个节点")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            } else if case .subscriptionURL(let url, _) = detectedKind {
                                Text(url)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.green.opacity(0.10))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.green.opacity(0.4), lineWidth: 1)
                        )
                    } else if let parseErrorText, !rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(parseErrorText)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // Editable Raw Input + Config Name
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("配置内容 / 订阅链接 / 节点文本")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if !rawInput.isEmpty {
                                Button("清空") {
                                    rawInput = ""
                                    detectedKind = nil
                                    parseErrorText = nil
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }

                        GlassWell(cornerRadius: 14) {
                            TextField("粘贴代理订阅链接、节点链接或 Clash YAML 内容...", text: $rawInput, axis: .vertical)
                                .lineLimit(3...6)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.caption.monospaced())
                                .padding(11)
                        }

                        GlassWell(cornerRadius: 12) {
                            HStack {
                                Text("保存文件名")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                TextField("shadowrocket-import", text: $configName)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .font(.caption.monospaced())
                                    .multilineTextAlignment(.trailing)
                                Text(".yaml")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                        }
                    }

                    if let importErrorText {
                        Text(importErrorText)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // Primary Glass Action CTA + Offline Staged Cache Button (Solves chicken-and-egg!)
                    VStack(spacing: 9) {
                        Button {
                            Task { await runImport() }
                        } label: {
                            HStack(spacing: 8) {
                                if store.isImportingConfig {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "arrow.up.circle.fill")
                                }
                                Text(store.isImportingConfig ? "正在转换并写入 F50 Pro..." : "立即写入 F50 Pro 并启用")
                                    .font(.subheadline.weight(.bold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                        }
                        .nativeGlassButton(prominent: true)
                        .disabled(detectedKind == nil || store.isImportingConfig)

                        Button {
                            Task { await runStageOnly() }
                        } label: {
                            Label("先用手机网拉取并暂存（稍后连 F50 Pro 一键推送）", systemImage: "tray.and.arrow.down.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 3)
                        }
                        .nativeGlassButton()
                        .disabled(detectedKind == nil || store.isImportingConfig)
                    }

                    // App-by-App 2-Step Quick Guide
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("怎么从手机已有代理工具导出？")
                                .font(.caption.weight(.bold))
                            Spacer()
                            Text("本机离线转换 · 隐私不上传")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Picker("来源工具", selection: $activeGuide) {
                            ForEach(SourceAppGuide.allCases) { g in
                                Text(g.rawValue).tag(g)
                            }
                        }
                        .pickerStyle(.segmented)

                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(activeGuide.steps.enumerated()), id: \.offset) { idx, step in
                                HStack(alignment: .top, spacing: 7) {
                                    Text("\(idx + 1)")
                                        .font(.caption2.weight(.bold).monospaced())
                                        .foregroundStyle(.white)
                                        .frame(width: 17, height: 17)
                                        .background(Circle().fill(Color.accentColor))
                                    Text(step)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        Text("说明：受 iOS 系统沙盒隐私保护，任何 App 都不能静默读取其他软件的内部数据；通过「复制 / 扫码 / 共享文件」1 次操作即可无缝导入。")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(13)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
                }
                .padding(16)
            }
            .navigationTitle("导入代理网络配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .onChange(of: rawInput) { _, newValue in
            analyze(newValue)
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task { await decodeQRCodeFromPhoto(item) }
        }
        .onAppear {
            if !store.incomingImportText.isEmpty {
                rawInput = store.incomingImportText
                store.incomingImportText = ""
                analyze(rawInput)
            }
        }
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: [.plainText, .yaml, .json, .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                if let text = try? String(contentsOf: url, encoding: .utf8) {
                    rawInput = text
                    let stem = url.deletingPathExtension().lastPathComponent
                    if !stem.isEmpty { configName = stem }
                    analyze(text)
                    store.hapticSuccessTrigger += 1
                } else {
                    importErrorText = "无法读取该文件（请确认是 UTF-8 文本格式）"
                }
            case .failure(let err):
                importErrorText = err.localizedDescription
            }
        }
        .sheet(isPresented: $showQRScanner) {
            QRScannerSheet { code in
                rawInput = code
                analyze(code)
                store.hapticSuccessTrigger += 1
            }
        }
        .presentationDetents([.large])
        .presentationCornerRadius(28)
    }

    // MARK: - Actions

    private func readClipboard() {
        store.hapticSelectionTrigger += 1
        if let str = UIPasteboard.general.string, !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rawInput = str
            analyze(str)
            if detectedKind != nil {
                store.hapticSuccessTrigger += 1
            }
        } else {
            parseErrorText = "剪贴板为空，请先复制代理订阅或节点链接。"
        }
    }

    private func analyze(_ text: String) {
        importErrorText = nil
        do {
            detectedKind = try ProxyConfigImporter.inspect(text)
            parseErrorText = nil
        } catch {
            detectedKind = nil
            parseErrorText = error.localizedDescription
        }
    }

    private func runImport() async {
        importErrorText = nil
        do {
            _ = try await store.smartImportConfig(rawText: rawInput, configName: configName)
            dismiss()
        } catch {
            importErrorText = error.localizedDescription
        }
    }

    private func runStageOnly() async {
        importErrorText = nil
        do {
            _ = try await store.stageConfigLocally(rawText: rawInput, configName: configName)
            dismiss()
        } catch {
            importErrorText = error.localizedDescription
        }
    }

    private func decodeQRCodeFromPhoto(_ item: PhotosPickerItem) async {
        selectedPhotoItem = nil
        guard let data = try? await item.loadTransferable(type: Data.self),
              let ciImage = CIImage(data: data),
              let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]) else {
            importErrorText = "未能从所选图片中识别到二维码"
            return
        }
        let features = detector.features(in: ciImage).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        if let first = features.first, !first.isEmpty {
            rawInput = first
            analyze(first)
            store.hapticSuccessTrigger += 1
        } else {
            importErrorText = "图片中未检测到清晰二维码，请确认截图完整。"
        }
    }

    private func importSourceTile(icon: String, tint: Color, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ImportSourceTileLabel(icon: icon, tint: tint, title: title, subtitle: subtitle)
        }
        .buttonStyle(.plain)
    }
}

private struct ImportSourceTileLabel: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.16))
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.75))
    }
}

// MARK: - Native AVFoundation QR Scanner Sheet

struct QRScannerSheet: View {
    var promptText: String = "对准代理订阅或节点二维码"
    let onScanned: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var unavailableReason: String? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                QRScannerRepresentable(
                    onScanned: { code in
                        onScanned(code)
                        dismiss()
                    },
                    onUnavailable: { reason in
                        unavailableReason = reason
                    }
                )
                .ignoresSafeArea()

                if let reason = unavailableReason {
                    VStack(spacing: 14) {
                        Image(systemName: "camera.fill.badge.ellipsis")
                            .font(.largeTitle)
                            .foregroundStyle(.orange)
                        Text("无法启动相机扫码")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                        Text(reason)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                        HStack(spacing: 10) {
                            if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                                Button("去系统设置开启") {
                                    openURL(settingsURL)
                                }
                                .nativeGlassButton(prominent: true)
                            }
                            Button("改用相册识图") {
                                dismiss()
                            }
                            .nativeGlassButton()
                        }
                    }
                    .padding(22)
                    .liquidGlassRounded(22)
                    .padding(24)
                } else {
                    VStack {
                        Spacer()
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.85), lineWidth: 2.5)
                            .frame(width: 240, height: 240)
                        Spacer()
                        Text(promptText)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .liquidGlassCapsule()
                            .padding(.bottom, 32)
                    }
                }
            }
            .navigationTitle("扫一扫")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}

private struct QRScannerRepresentable: UIViewControllerRepresentable {
    let onScanned: (String) -> Void
    let onUnavailable: (String) -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let vc = QRScannerViewController()
        vc.onScanned = onScanned
        vc.onUnavailable = onUnavailable
        return vc
    }

    func updateUIViewController(_ uiViewController: QRScannerViewController, context: Context) {}
}

private struct SendableCaptureSession: @unchecked Sendable {
    let session: AVCaptureSession
}

private final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onScanned: ((String) -> Void)?
    var onUnavailable: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var hasHandled = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let auth = AVCaptureDevice.authorizationStatus(for: .video)
        switch auth {
        case .authorized:
            configureCaptureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if granted {
                        self.configureCaptureSession()
                    } else {
                        self.onUnavailable?("相机权限被拒绝，请在系统设置开启权限，或关闭后使用「相册二维码」识别。")
                    }
                }
            }
        case .denied, .restricted:
            onUnavailable?("未授权使用相机，请在系统设置中开启相机权限，或直接返回使用「相册二维码」识别。")
        @unknown default:
            onUnavailable?("当前设备暂不支持相机扫码，请改用「相册二维码」识别。")
        }
    }

    private func configureCaptureSession() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            onUnavailable?("未检测到可用后置摄像头，请返回使用「相册二维码」导入。")
            return
        }

        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            onUnavailable?("二维码识别通道初始化失败，请改用「相册二维码」。")
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        self.previewLayer = preview

        let box = SendableCaptureSession(session: self.session)
        DispatchQueue.global(qos: .userInitiated).async {
            box.session.startRunning()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let box = SendableCaptureSession(session: self.session)
        DispatchQueue.global(qos: .userInitiated).async {
            if box.session.isRunning { box.session.stopRunning() }
        }
    }

    nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let code = obj.stringValue, !code.isEmpty else { return }
        Task { @MainActor in
            guard !self.hasHandled else { return }
            self.hasHandled = true
            self.session.stopRunning()
            self.onScanned?(code)
        }
    }
}
