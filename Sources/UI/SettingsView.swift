import SwiftUI

/// 底部第 4 个 Tab：设置。
/// 全局导入、公网安装 / 缓存管理 / 续签助手二级入口、关于与安装帮助；
/// 证书管理已独立为底部「证书」Tab，不在此重复展示。
struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @ObservedObject private var r2 = R2ConfigStore.shared

    @State private var importing = false
    @State private var diskFree: Int64 = 0

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    private var freeText: String {
        ByteCountFormatter.string(fromByteCount: diskFree, countStyle: .file)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("文件导入") {
                    Button {
                        importFile()
                    } label: {
                        HStack(spacing: 10) {
                            if importing { ProgressView().controlSize(.small) }
                            Label("导入文件", systemImage: "folder.badge.plus")
                        }
                    }
                    .disabled(importing)
                    Text("支持 .ipa / .p12 / .mobileprovision：IPA 自动归入「资源」；证书和描述文件会跳到「证书」页，按提示输入 p12 密码即可。也可以在微信或「文件」App 里用「用其他应用打开」发到无忧签。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    NavigationLink {
                        R2SettingsScreen()
                    } label: {
                        HStack(spacing: 12) {
                            SettingsIcon(system: "icloud.and.arrow.up.fill",
                                         tint: Color(red: 0.20, green: 0.55, blue: 0.95))
                            Text("公网安装")
                            Spacer(minLength: 8)
                            Text(r2.isConfigured ? "已配置" : "未配置")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    NavigationLink {
                        CacheSettingsScreen()
                    } label: {
                        HStack(spacing: 12) {
                            SettingsIcon(system: "internaldrive.fill",
                                         tint: Color(red: 0.95, green: 0.62, blue: 0.22))
                            Text("缓存管理")
                            Spacer(minLength: 8)
                            Text("剩余 \(freeText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    NavigationLink {
                        RenewHelperView()
                    } label: {
                        HStack(spacing: 12) {
                            SettingsIcon(system: "arrow.triangle.2.circlepath",
                                         tint: Color(red: 0.30, green: 0.68, blue: 0.45))
                            Text("续签助手")
                            Spacer(minLength: 8)
                            Text("BariStore / 容器")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("分发与存储")
                } footer: {
                    Text("R2 密钥仅保存在本机钥匙串；缓存可在「缓存管理」内清理，不影响已签名成品与证书；免费账号 7 天续签见「续签助手」。")
                }

                Section {
                    NavigationLink {
                        UDIDFetchView()
                    } label: {
                        HStack(spacing: 12) {
                            SettingsIcon(system: "iphone",
                                         tint: Color(red: 0.36, green: 0.45, blue: 0.62))
                            Text("本机 UDID")
                            Spacer(minLength: 8)
                            Text("Apple ID 自签")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("设备与账号")
                } footer: {
                    Text("通过一次性描述文件回调采集本机 UDID，仅用于免费 Apple ID 签名；采集服务可使用 deploy/udid-worker 自建。")
                }

                Section("关于") {
                    LabeledContent("版本", value: versionText)
                    LabeledContent("Bundle ID", value: "com.wysign.app")
                    LabeledContent("签名引擎", value: "zsign（端内）")
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("签名后怎么安装？")
                            .font(.subheadline.weight(.semibold))
                        Text("1. 在「公网安装」里配置 Cloudflare R2 后，签名完成可自动上传并唤起系统安装，也可在「已签名」页点成品，在气泡菜单选「安装」；\n2. 未配置 R2 时，可在「已签名」页点成品选「分享」，存到「文件」/ AirDrop，再用电脑端工具安装；\n3. 免费 Apple ID 包可在「续签助手」里走 BariStore / LiveContainer 续签；直接访问 127.0.0.1 的本地链接由系统安装守护进程发起、无法回到本 App，已验证不可用。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    VStack(spacing: 4) {
                        Text("无忧签 WYSign")
                            .font(.footnote.weight(.semibold))
                        Text(versionText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("com.wysign.app")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                WYPageHeader("设置")
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { diskFree = StorageInfo.freeBytes() }
        }
    }

    private func importFile() {
        importing = true
        DocumentPicker.present(onImporting: { importing = true }) { result in
            importing = false
            switch result {
            case .success(let url):
                state.classifyImportedFile(url)
            case .failure(let err):
                if !(err is DocumentPickerCancellation) {
                    state.errorMessage = err.localizedDescription
                }
            }
        }
    }
}

/// 设置主界面统一的彩色圆角小图标。
private struct SettingsIcon: View {
    let system: String
    let tint: Color

    var body: some View {
        Image(systemName: system)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(tint)
            )
    }
}

// MARK: - 缓存管理二级页

struct CacheSettingsScreen: View {
    @EnvironmentObject var state: AppState

    @State private var signCache: Int64 = 0
    @State private var iconCache: Int64 = 0
    @State private var freeBytes: Int64 = 0
    @State private var showClearDone = false

    private var totalCache: Int64 { signCache + iconCache }

    var body: some View {
        Form {
            Section("空间占用") {
                LabeledContent("签名临时缓存", value: format(signCache))
                LabeledContent("图标缓存", value: format(iconCache))
                LabeledContent("缓存合计", value: format(totalCache))
                LabeledContent("设备剩余空间", value: format(freeBytes))
            }

            Section {
                Button(role: .destructive) {
                    clearAll()
                } label: {
                    Label("清除缓存", systemImage: "trash")
                }
                .disabled(state.busy || totalCache == 0)
            } footer: {
                Text("只清理可重新生成的签名临时文件与应用图标缓存，不会删除已签名成品、导入的 IPA 原包和证书。")
            }
        }
        .navigationTitle("缓存管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear { refresh() }
        .alert("缓存已清理", isPresented: $showClearDone) {
            Button("好", role: .cancel) {}
        } message: {
            Text("签名临时文件与图标缓存已清除，已签名成品和证书不受影响。")
        }
    }

    private func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func refresh() {
        signCache = state.cacheSize()
        iconCache = StorageInfo.iconCacheBytes()
        freeBytes = StorageInfo.freeBytes()
    }

    private func clearAll() {
        state.clearCaches()
        StorageInfo.removeIconCache()
        refresh()
        showClearDone = true
    }
}

// MARK: - 磁盘 / 缓存目录统计

enum StorageInfo {
    /// 当前沙盒所在卷的可用容量（iOS 上近似整机剩余空间）。
    static func freeBytes() -> Int64 {
        let home = NSHomeDirectory()
        guard let attrs = try? FileManager.default.attributesOfFileSystem(forPath: home),
              let free = attrs[.systemFreeSize] as? NSNumber else { return 0 }
        return free.int64Value
    }

    static func iconCacheURL() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WYIcons", isDirectory: true)
    }

    static func iconCacheBytes() -> Int64 {
        directorySize(iconCacheURL())
    }

    static func removeIconCache() {
        try? FileManager.default.removeItem(at: iconCacheURL())
    }

    static func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey],
            options: []
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return total
    }
}
