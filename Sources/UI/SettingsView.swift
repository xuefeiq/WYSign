import SwiftUI

/// 底部第 4 个 Tab：设置。
/// 只保留全局导入、公网安装入口、缓存、关于与安装帮助；
/// 证书管理已独立为底部「证书」Tab，不再在此重复展示。
struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @ObservedObject private var r2 = R2ConfigStore.shared

    @State private var importing = false
    @State private var cacheBytes: Int64 = 0
    @State private var showClearDone = false

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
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

                Section("分发") {
                    NavigationLink {
                        R2SettingsScreen()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "icloud.and.arrow.up.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color.blue)
                                )
                            Text("公网安装")
                            Spacer(minLength: 8)
                            Text(r2.isConfigured ? "已配置" : "未配置")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("配置你自己的 Cloudflare R2 后，签名成品可上传并通过 HTTPS 一键安装；密钥仅保存在本机钥匙串。")
                }

                Section("存储") {
                    LabeledContent("签名临时缓存", value: ByteCountFormatter.string(fromByteCount: cacheBytes, countStyle: .file))
                    Button(role: .destructive) {
                        state.clearCaches()
                        refreshCacheSize()
                        showClearDone = true
                    } label: {
                        Label("清理临时缓存", systemImage: "trash")
                    }
                    .disabled(state.busy)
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
                        Text("1. 在「公网安装」里配置 Cloudflare R2 后，签名完成可自动上传并唤起系统安装，也可在「已签名」页点成品，在气泡菜单选「安装」；\n2. 未配置 R2 时，可在「已签名」页点成品选「分享」，存到「文件」/ AirDrop，再用电脑端工具安装；\n3. 直接访问 127.0.0.1 的本地链接由系统安装守护进程发起、无法回到本 App，已验证不可用。")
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
            .onAppear { refreshCacheSize() }
            .alert("已清理", isPresented: $showClearDone) {
                Button("好", role: .cancel) {}
            } message: {
                Text("签名临时文件已清理，不影响已签名成品和证书。")
            }
        }
    }

    private func refreshCacheSize() {
        cacheBytes = state.cacheSize()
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
