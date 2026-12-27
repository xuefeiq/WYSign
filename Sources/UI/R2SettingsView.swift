import SwiftUI

/// 「设置 → 公网安装」二级页：查看 / 编辑 Cloudflare R2 配置。
/// 密钥只保存在本机钥匙串（R2ConfigStore），留空 Secret 表示不修改。
struct R2SettingsScreen: View {
    @ObservedObject private var store = R2ConfigStore.shared

    @State private var account = ""
    @State private var bucket = ""
    @State private var base = ""
    @State private var ak = ""
    @State private var sk = ""
    @State private var savedHint = false

    var body: some View {
        Form {
            Section("存储桶") {
                TextField("Account ID", text: $account)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("桶名", text: $bucket)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("公开访问域名", text: $base)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
            }

            Section {
                TextField("Access Key ID", text: $ak)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField(
                    store.secretAccessKey.isEmpty ? "Secret Access Key" : "已保存（留空表示不修改）",
                    text: $sk
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            } header: {
                Text("访问密钥")
            } footer: {
                Text("Access Key / Secret Key 仅保存在本机钥匙串。在 Cloudflare R2「管理 API 令牌」创建，权限选「对象读和写」并限定到本桶；密钥可随时在后台吊销。")
            }

            Section {
                Button {
                    save()
                } label: {
                    Label("保存 R2 配置", systemImage: "checkmark.circle.fill")
                }
            } footer: {
                statusFooter
            }
        }
        .navigationTitle("公网安装")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear {
            account = store.accountID
            bucket = store.bucket
            base = store.publicBase
            ak = store.accessKeyID
        }
    }

    @ViewBuilder
    private var statusFooter: some View {
        if savedHint {
            Text("已保存。签名完成后可自动上传并唤起安装。")
                .foregroundStyle(.green)
        } else if store.isConfigured {
            Text("当前配置完整，可在签名后使用一键安装。")
                .foregroundStyle(.secondary)
        } else {
            Text("还缺 Access Key / Secret Key，按上方说明创建后填入。")
                .foregroundStyle(.secondary)
        }
    }

    private func save() {
        store.save(
            accountID: account.trimmingCharacters(in: .whitespaces),
            bucket: bucket.trimmingCharacters(in: .whitespaces),
            publicBase: base.trimmingCharacters(in: .whitespaces),
            accessKeyID: ak.trimmingCharacters(in: .whitespaces),
            secretAccessKey: sk
        )
        sk = ""
        savedHint = true
    }
}
