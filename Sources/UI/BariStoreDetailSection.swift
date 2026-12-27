import SwiftUI

/// 已签名详情页里的「续签 / 容器」分区：
/// - 配置 R2 后一键上传并拉起 BariStore 导入（可进 LiveContainer）；
/// - 未配置时走系统分享，存「文件」后在 BariStore 内 Add IPA。
struct BariStoreDetailSection: View {
    let record: SignedRecord
    let ipaURL: URL

    @ObservedObject private var r2 = R2ConfigStore.shared

    @State private var sending = false
    @State private var progress: Double = 0
    @State private var alertMessage: String?

    var body: some View {
        Section("续签 / 容器（BariStore · LiveContainer）") {
            Button {
                Task { await send() }
            } label: {
                HStack(spacing: 10) {
                    Label("发送到 BariStore / LiveContainer",
                          systemImage: "arrow.down.app.fill")
                    if sending {
                        Spacer()
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .disabled(sending)

            Button {
                SystemShare.present([ipaURL])
            } label: {
                Label("分享 IPA（存到「文件」/ AirDrop）",
                      systemImage: "square.and.arrow.up")
            }

            if sending {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: progress)
                    Text("正在上传到公网，完成后自动拉起 BariStore…")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else if !r2.isConfigured {
                Text("未配置「设置 → 公网安装」：可先分享存到「文件」，再在 BariStore 里 Add IPA；配置 R2 后可一键发送。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .alert("提示", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private func send() async {
        sending = true
        progress = 0.02
        do {
            let opened = try await BariStoreSender.send(
                record: record,
                ipaURL: ipaURL
            ) { value in
                progress = 0.05 + 0.9 * value
            }
            sending = false
            if !opened {
                alertMessage = BariStoreSender.SendError.openFailed.errorDescription
            }
        } catch let error as BariStoreSender.SendError {
            sending = false
            alertMessage = error.errorDescription
        } catch {
            sending = false
            alertMessage = "发送失败：\(error.localizedDescription)"
        }
    }
}
