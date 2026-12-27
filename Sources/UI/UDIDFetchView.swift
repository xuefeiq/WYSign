import SwiftUI
import UIKit

/// M1：通过自建 Cloudflare Worker + OTA 描述文件回调采集本机 UDID。
/// App 只负责打开描述文件下载地址并轮询结果；描述文件安装在系统「设置」中完成。
struct UDIDFetchView: View {
    @AppStorage("wysign.udidWorkerBase") private var workerBase = ""
    @AppStorage("wysign.deviceUDID") private var udid = ""
    @AppStorage("wysign.deviceName") private var deviceName = ""
    @AppStorage("wysign.deviceProduct") private var product = ""
    @AppStorage("wysign.iosVersion") private var iosVersion = ""
    @AppStorage("wysign.udidFetchedAt") private var fetchedAt: Double = 0

    @State private var token: String?
    @State private var polling = false
    @State private var statusText = "填写 Worker 地址后开始。"
    @State private var pollTask: Task<Void, Never>?
    @Environment(\.openURL) private var openURL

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
                    start()
                } label: {
                    HStack {
                        if polling { ProgressView().controlSize(.small) }
                        Label(polling ? "等待安装并回调…" : (udid.isEmpty ? "获取本机 UDID" : "重新获取"),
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
                Text("点击后会跳到 Safari 下载描述文件；请按提示到「设置 → 通用 → VPN与设备管理」完成安装。描述文件未经过苹果签名，出现红色未验证提示属正常，它只上报 UDID。")
            }

            if !udid.isEmpty {
                Section("当前 UDID") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(udid)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                        if !deviceName.isEmpty || !product.isEmpty {
                            Text([deviceName, product, iosVersion]
                                .filter { !$0.isEmpty }
                                .joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !fetchedDateText.isEmpty {
                            Text("获取时间：\(fetchedDateText)")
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

            Section("安装后没反应？") {
                Button("我已安装，立即查询") {
                    if let token {
                        pollTask?.cancel()
                        pollTask = Task { await poll(token: token) }
                    } else {
                        statusText = "请先点「获取本机 UDID」生成会话。"
                    }
                }
                .disabled(token == nil || polling)
                Text("回调依赖手机能访问 Worker（蜂窝/Wi‑Fi 均可）。若安装末尾提示描述文件错误，只要 UDID 已上报，可忽略并回到本页查询；完成后可在系统设置删除该描述文件。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("本机 UDID")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onDisappear { pollTask?.cancel() }
    }

    // MARK: - 流程

    private func start() {
        guard let baseURL = URL(string: trimmedBase),
              let scheme = baseURL.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              baseURL.host?.isEmpty == false else {
            statusText = "请填写合法的 http(s) Worker 地址。"
            return
        }

        let token = UUID().uuidString.lowercased()
        self.token = token
        udid = ""
        statusText = "正在打开描述文件下载…"

        guard let installURL = URL(string: "\(trimmedBase)/p/\(token)") else {
            statusText = "拼接描述文件地址失败。"
            return
        }
        openURL(installURL)

        pollTask?.cancel()
        polling = true
        pollTask = Task { await poll(token: token) }
    }

    private func cancelPolling() {
        pollTask?.cancel()
        polling = false
        statusText = "已取消等待，可稍后点「立即查询」。"
    }

    @MainActor
    private func poll(token: String) async {
        defer { polling = false }
        let base = trimmedBase
        // 最多等待约 3 分钟（72 × 2.5s）。
        for _ in 0..<72 {
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if Task.isCancelled { return }

            guard let url = URL(string: "\(base)/api/poll?token=\(token)") else { continue }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse else { continue }
                if http.statusCode == 404 {
                    statusText = "会话已过期，请重新获取。"
                    return
                }
                guard http.statusCode == 200,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else { continue }

                if json["status"] as? String == "ready",
                   let value = json["udid"] as? String,
                   !value.isEmpty {
                    udid = value
                    deviceName = json["deviceName"] as? String ?? ""
                    product = json["product"] as? String ?? ""
                    iosVersion = json["version"] as? String ?? ""
                    fetchedAt = Date().timeIntervalSince1970
                    statusText = "已获取本机 UDID，后续 Apple ID 自签将使用它。"
                    return
                }
                statusText = "等待系统安装描述文件并回调…"
            } catch {
                statusText = "网络异常，正在重试：\(error.localizedDescription)"
            }
        }
        statusText = "等待超时。完成描述文件安装后可点「我已安装，立即查询」。"
    }
}
