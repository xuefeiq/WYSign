import SwiftUI
import UIKit

/// M1：通过自建 Cloudflare Worker + OTA 描述文件回调采集本机 UDID。
/// 自动通道受网络限制时，可用手动粘贴 / 数据线读取的 UDID 兜底。
struct UDIDFetchView: View {
    @AppStorage("wysign.udidWorkerBase") private var workerBase = ""
    @AppStorage("wysign.deviceUDID") private var udid = ""
    @AppStorage("wysign.deviceName") private var deviceName = ""
    @AppStorage("wysign.deviceProduct") private var product = ""
    @AppStorage("wysign.iosVersion") private var iosVersion = ""
    @AppStorage("wysign.udidFetchedAt") private var fetchedAt: Double = 0
    @AppStorage("wysign.udidSource") private var udidSource = ""
    /// 最近一次采集会话 token，持久化以便 App 被系统回收/重启后仍能手动查询（KV 30 分钟有效）。
    @AppStorage("wysign.udidSessionToken") private var savedToken = ""

    @State private var token: String?
    @State private var polling = false
    @State private var statusText = "填写 Worker 地址后开始；当前网络受限时，可直接在下方手动输入 UDID。"
    @State private var pollTask: Task<Void, Never>?
    @State private var manualText = ""
    @State private var showHealthAlert = false
    @State private var healthMessage = ""
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    private enum PollOutcome {
        case ready, waiting, expired, failed
    }

    private var trimmedBase: String {
        workerBase
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private var fetchedDateText: String {
        guard fetchedAt > 0 else { return "" }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: fetchedAt))
    }

    private var sourceLabel: String {
        switch udidSource {
        case "worker":
            return "来源：描述文件自动采集"
        case "manual":
            return "来源：手动录入"
        case "usb":
            return "来源：数据线读取"
        default:
            return ""
        }
    }

    var body: some View {
        Form {
            Section("采集服务") {
                TextField("https://wysign-udid.xxx.workers.dev", text: $workerBase)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Text("地址来自 deploy/udid-worker 部署后的 Worker 域名，仅保存在本机。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button {
                    startTapped()
                } label: {
                    HStack {
                        if polling { ProgressView().controlSize(.small) }
                        Label(polling ? "正在检测 / 等待安装回调…" : (udid.isEmpty ? "获取本机 UDID" : "重新获取"),
                              systemImage: "iphone.and.arrow.forward")
                    }
                }
                .disabled(polling)

                if polling {
                    Button(role: .cancel) {
                        cancelPolling()
                    } label: {
                        Label("取消等待", systemImage: "xmark.circle")
                    }
                }

                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } footer: {
                Text("点击后会先检测服务连通性，再跳到 Safari 下载描述文件；请按提示到「设置 → 通用 → VPN与设备管理」完成安装。描述文件未经过苹果签名，出现红色未验证提示属正常，它只上报 UDID。")
            }

            Section("安装后没反应？") {
                Button("我已安装，立即查询") {
                    guard let current = resolvedToken() else {
                        statusText = "请先点「获取本机 UDID」生成会话。"
                        return
                    }
                    pollTask?.cancel()
                    polling = true
                    pollTask = Task { await poll(token: current) }
                }
                .disabled((token == nil && savedToken.isEmpty) || polling)
                Text("回调依赖手机能访问 Worker（蜂窝/Wi‑Fi 均可）。从系统设置装完描述文件切回本页时会自动查询；若安装末尾提示描述文件错误，只要 UDID 已上报，可忽略并回到本页查询；完成后可在系统设置删除该描述文件。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !udid.isEmpty {
                Section("当前 UDID") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(udid)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                        if !sourceLabel.isEmpty {
                            Text(sourceLabel)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if !deviceName.isEmpty || !product.isEmpty {
                            Text([deviceName, product, iosVersion]
                                .filter { !$0.isEmpty }
                                .joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !fetchedDateText.isEmpty {
                            Text("保存时间：\(fetchedDateText)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Button {
                        UIPasteboard.general.string = udid
                        statusText = "UDID 已复制。"
                    } label: {
                        Label("复制 UDID", systemImage: "doc.on.doc")
                    }
                }
            }

            Section {
                TextField("00008110-001A2B3C4D5E6F7A 或 40 位字符", text: $manualText)
                    .font(.system(.footnote, design: .monospaced))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .autocapitalization(.allCharacters)

                HStack {
                    Button {
                        pasteManual()
                    } label: {
                        Label("粘贴", systemImage: "doc.on.clipboard")
                    }
                    Button {
                        saveManual()
                    } label: {
                        Label("保存 UDID", systemImage: "checkmark.circle")
                    }
                }
            } header: {
                Text("手动输入 / 数据线读取")
            } footer: {
                Text("iPhone 本机设置不显示完整 UDID。可用数据线连电脑，在 iTunes 设备摘要页点「序列号」切换到 UDID，或用爱思助手 / WYSign 电脑端读取后粘贴。保存后同样用于后续设备注册与自签。")
            }
        }
        .navigationTitle("本机 UDID")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear {
            // App 重启后从持久化会话恢复 token，使「立即查询」仍可用（KV 30 分钟内）。
            if token == nil, !savedToken.isEmpty {
                token = savedToken
            }
        }
        .onChange(of: scenePhase) { phase in
            // 从 Safari / 系统设置安装描述文件后切回 App：后台轮询可能已被挂起，
            // 回前台立即做若干次短查询补齐结果。
            guard phase == .active, udid.isEmpty, let current = resolvedToken() else { return }
            pollTask?.cancel()
            polling = true
            pollTask = Task { await foregroundRefresh(token: current) }
        }
        .onDisappear { pollTask?.cancel() }
        .alert("无法连接采集服务", isPresented: $showHealthAlert) {
            Button("改用手动输入", role: .cancel) {
                statusText = "请在下方「手动输入 / 数据线读取」中粘贴 UDID。"
            }
            Button("仍要打开 Safari") { beginProfileFlow() }
        } message: {
            Text(healthMessage)
        }
    }

    // MARK: - 输入校验

    /// 去掉横线 / 空格并大写；接受新机 24/25 位与旧机 40 位十六进制。
    private func normalizeUDID(_ raw: String) -> String? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard [24, 25, 40].contains(cleaned.count),
              cleaned.allSatisfy({ $0.isHexDigit }) else {
            return nil
        }
        return cleaned
    }

    private func resolvedToken() -> String? {
        if let token, !token.isEmpty { return token }
        if !savedToken.isEmpty {
            token = savedToken
            return savedToken
        }
        return nil
    }

    private func pasteManual() {
        guard let text = UIPasteboard.general.string?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            statusText = "剪贴板里没有文本。"
            return
        }
        manualText = text
        statusText = "已从剪贴板粘贴，确认无误后点「保存 UDID」。"
    }

    private func saveManual() {
        guard let value = normalizeUDID(manualText) else {
            statusText = "UDID 格式不正确：应为 24/25 位（新机，可含横线）或 40 位十六进制字符。"
            return
        }
        pollTask?.cancel()
        polling = false
        token = nil
        savedToken = ""
        udid = value
        udidSource = "manual"
        deviceName = ""
        product = ""
        iosVersion = ""
        fetchedAt = Date().timeIntervalSince1970
        manualText = ""
        statusText = "已手动保存 UDID，可用于后续设备注册。"
    }

    // MARK: - 自动采集流程

    private func validBaseURL() -> URL? {
        guard let url = URL(string: trimmedBase),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host?.isEmpty == false else {
            return nil
        }
        return url
    }

    private func startTapped() {
        guard let baseURL = validBaseURL() else {
            statusText = "请填写合法的 http(s) Worker 地址。"
            return
        }

        pollTask?.cancel()
        polling = true
        statusText = "正在检测采集服务连通性…"
        let base = trimmedBase

        Task {
            let reachable = await checkHealth(base: base)
            if reachable {
                beginProfileFlow()
            } else {
                polling = false
                healthMessage = "手机当前网络无法连接 \(baseURL.host ?? "采集服务")。\n\nworkers.dev 在部分网络下可能被限制，可切换 Wi‑Fi / 代理后重试，或直接手动输入 UDID；也可以仍尝试打开 Safari（当前网络下可能依旧失败）。"
                showHealthAlert = true
            }
        }
    }

    /// 短超时探测 Worker /health，避免跳到 Safari 后才白屏报错。
    private func checkHealth(base: String) async -> Bool {
        guard let url = URL(string: "\(base)/health") else { return false }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (_, response) = try await session.data(from: url)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    private func beginProfileFlow() {
        let token = UUID().uuidString.lowercased()
        self.token = token
        savedToken = token
        udid = ""
        udidSource = "worker"
        statusText = "正在打开描述文件下载…"

        guard let installURL = URL(string: "\(trimmedBase)/p/\(token)") else {
            polling = false
            statusText = "拼接描述文件地址失败。"
            return
        }
        openURL(installURL)

        pollTask?.cancel()
        pollTask = Task { await poll(token: token) }
    }

    private func cancelPolling() {
        pollTask?.cancel()
        polling = false
        statusText = "已取消等待，可稍后点「立即查询」。"
    }

    // MARK: - 轮询

    @MainActor
    private func applySuccess(_ json: [String: Any], udid value: String) {
        udid = value
        udidSource = "worker"
        deviceName = json["deviceName"] as? String ?? ""
        product = json["product"] as? String ?? ""
        iosVersion = json["version"] as? String ?? ""
        fetchedAt = Date().timeIntervalSince1970
        savedToken = ""
        statusText = "已获取本机 UDID，后续 Apple ID 自签将使用它。"
        pollTask?.cancel()
        polling = false
    }

    /// 查询一次轮询接口；404 视为会话过期并清除持久 token。
    @MainActor
    private func queryOnce(token: String) async -> PollOutcome {
        let base = trimmedBase
        guard let url = URL(string: "\(base)/api/poll?token=\(token)") else { return .failed }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse else { return .failed }
            if http.statusCode == 404 {
                statusText = "会话已过期，请重新获取。"
                self.token = nil
                savedToken = ""
                polling = false
                return .expired
            }
            guard http.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return .failed }

            if json["status"] as? String == "ready",
               let value = json["udid"] as? String,
               !value.isEmpty {
                applySuccess(json, udid: value)
                return .ready
            }
            return .waiting
        } catch {
            return .failed
        }
    }

    @MainActor
    private func poll(token: String) async {
        defer { polling = false }
        // 最多等待约 3 分钟（72 × 2.5s）。App 在前台时使用；进后台后由回前台刷新接管。
        for _ in 0..<72 {
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if Task.isCancelled { return }

            let outcome = await queryOnce(token: token)
            switch outcome {
            case .ready, .expired:
                return
            case .failed:
                statusText = "网络异常，正在重试…"
            case .waiting:
                statusText = "等待系统安装描述文件并回调…"
            }
        }
        statusText = "等待超时。完成描述文件安装后可点「我已安装，立即查询」。"
    }

    /// 从设置/Safari 回到 App 时的短重试：约 20 秒，覆盖回调稍晚于界面切换的情况。
    @MainActor
    private func foregroundRefresh(token: String) async {
        defer { polling = false }
        for _ in 0..<10 {
            if Task.isCancelled { return }
            let outcome = await queryOnce(token: token)
            if outcome == .ready || outcome == .expired { return }
            if outcome == .waiting {
                statusText = "正在查询安装回调…"
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
        if udid.isEmpty {
            statusText = "暂未收到回调。若已完成描述文件安装，可点「我已安装，立即查询」。"
        }
    }
}
