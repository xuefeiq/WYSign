import SwiftUI
import UIKit
import UserNotifications

/// 设置 → 续签助手：BariStore + LiveContainer 免费账号续签引导。
/// 只做引导、命令复制、链接拉起与到期本地提醒；不内嵌第三方代码、不持有 Apple ID。
struct RenewHelperView: View {
    @EnvironmentObject private var state: AppState

    @State private var alertMessage: String?

    var body: some View {
        Form {
            Section {
                Text("免费 Apple ID 签名的描述文件约 7 天失效。BariStore 跑在 a-Shell 内，自身不占 3 个 App 槽位；配合 LiveContainer 时，容器内应用共用宿主描述文件，刷新一次宿主即可继续打开。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("一、首次准备（iOS 27 可全程本机，无需电脑）") {
                stepRow("1", "安装 a-Shell mini 与 LocalDevVPN（或 Clash Mi 回环）")
                linkButton("获取 a-Shell mini", BariStoreLinks.aShellMiniAppStore)
                linkButton("获取 LocalDevVPN", BariStoreLinks.localDevVPNAppStore)

                stepRow("2", "连接回环 VPN（LocalDevVPN 一键 Connect；用 Clash Mi 可订阅下方配置）")
                copyButton("复制 Clash Mi 回环订阅地址", BariStoreLinks.loopbackSubscription)

                stepRow("3", "打开 a-Shell mini，粘贴安装命令并回车：")
                commandCard(BariStoreLinks.installCommand)
                copyButton("复制安装命令", BariStoreLinks.installCommand)

                stepRow("4", "安装完成后输入 baristore，按向导完成：回环 VPN → 开发者模式 → 本机配对 → 登录 Apple ID。建议使用测试小号。")
            }

            Section("二、日常续签") {
                Text("手动：打开 BariStore → My Apps，对 LiveContainer 或各 App 点 Refresh；也可在 a-Shell 执行：")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                commandCard(BariStoreLinks.refreshCommand)
                copyButton("复制 refresh 命令", BariStoreLinks.refreshCommand)

                Button {
                    open(BariStoreLinks.shortcutsURL)
                } label: {
                    Label("打开「快捷指令」配置自动续签", systemImage: "square.grid.2x2")
                }

                Text("自动：新建快捷指令，依次为「连接 LocalDevVPN → 等待 3 秒 → a-Shell Execute Command：baristore refresh（Open the app 选 No）→ 断开 VPN / 通知」；再到「自动化」建每日定时并关闭运行前询问。iOS 调度可能延迟，到期前请手动确认一次。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Section("三、把无忧签签好的包送进去") {
                Text("• 已配置公网安装（R2）：到「已签名 → 成品详情」点「发送到 BariStore / LiveContainer」，自动上传并拉起 BariStore 导入。\n• 未配置 R2：在成品详情点「分享 IPA」存到「文件」，再在 BariStore 里 Add IPA。\n• 证书可在「证书」页左滑「导出」，把 p12 与描述文件存到文件，BariStore / SideStore 均可导入。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("四、本机证书有效期") {
                if state.certs.isEmpty {
                    Text("还没有导入证书。BariStore 内用 Apple ID 申请的描述文件由它自行刷新；这里展示无忧签导入的 p12 / 描述文件有效期。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(state.certs) { cert in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(cert.alias.isEmpty ? cert.kind.displayName : cert.alias)
                                    .font(.subheadline)
                                Text(cert.kind.displayName)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Text(expiryText(cert))
                                .font(.caption)
                                .foregroundStyle(expiryColor(cert))
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    Button {
                        scheduleReminders()
                    } label: {
                        Label("添加到期前本地提醒", systemImage: "bell.badge")
                    }
                }
            }

            Section("五、限制与排错") {
                bullet("LiveContainer 不支持 Widget / 扩展（appex）与远程推送，容器内应用也不做独立沙盒隔离；含扩展的包继续走独立 OTA / 企业签安装。")
                bullet("刷新失败先确认回环 VPN 已连接；登录失效则退出 Apple ID 重登；服务器异常可切换 Anisette；仍失败隔几小时再试。")
                bullet("续签时保持 a-Shell / BariStore 在后台，不要划掉；免费账号存在 Apple 风控风险，请使用小号、固定网络、降低频率。")
                bullet("BariStore、LiveContainer、LocalDevVPN 均为第三方工具，与无忧签相互独立；Apple ID 与证书不经过无忧签服务器。")
            }
        }
        .navigationTitle("续签助手")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .alert("提示", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    // MARK: - 小组件

    private func stepRow(_ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(n)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.accentColor))
            Text(text).font(.footnote)
            Spacer()
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•").foregroundStyle(.secondary)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func commandCard(_ text: String) -> some View {
        Text(text)
            .font(.system(.footnote, design: .monospaced))
            .textSelection(.enabled)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func linkButton(_ title: String, _ url: String) -> some View {
        Button { open(url) } label: {
            Label(title, systemImage: "arrow.up.right.square")
        }
    }

    private func copyButton(_ title: String, _ text: String) -> some View {
        Button {
            UIPasteboard.general.string = text
            alertMessage = "已复制：\n\(text)"
        } label: {
            Label(title, systemImage: "doc.on.doc")
        }
    }

    private func expiryText(_ cert: CertBundle) -> String {
        guard cert.expireAt != nil else { return "有效期未知" }
        if cert.isExpired { return "已过期\n\(cert.expireText)" }
        return "剩 \(cert.remainingDays) 天\n\(cert.expireText)"
    }

    private func expiryColor(_ cert: CertBundle) -> Color {
        if cert.isExpired { return .red }
        if cert.remainingDays <= 7 { return .orange }
        return .secondary
    }

    private func open(_ value: String) {
        guard let url = URL(string: value) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - 本地到期提醒

    private func scheduleReminders() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            Task { @MainActor in
                if let error {
                    alertMessage = "通知授权失败：\(error.localizedDescription)"
                    return
                }
                guard granted else {
                    alertMessage = "未获得通知权限，可在系统「设置 → 通知」中为无忧签开启。"
                    return
                }
                addReminders()
            }
        }
    }

    private func addReminders() {
        let center = UNUserNotificationCenter.current()
        let cal = Calendar.current
        var count = 0

        for cert in state.certs {
            guard let expire = cert.expireAt, expire > Date() else { continue }
            let name = cert.alias.isEmpty ? cert.kind.displayName : cert.alias

            let triggers: [(suffix: String, dayOffset: Int, sameDayText: String)] = [
                ("1d", -1, "明天到期"),
                ("0d", 0, "今天到期")
            ]

            for item in triggers {
                guard let shifted = cal.date(byAdding: .day, value: item.dayOffset, to: expire),
                      let fire = cal.date(bySettingHour: 9, minute: 0, second: 0, of: shifted),
                      fire > Date() else { continue }

                let content = UNMutableNotificationContent()
                content.title = "证书即将到期"
                content.body = "「\(name)」\(item.sameDayText)（\(cert.expireText)），请及时续签或更换证书。"
                content.sound = .default

                let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let id = "wysign.expiry.\(cert.id.uuidString).\(item.suffix)"
                center.removePendingNotificationRequests(withIdentifiers: [id])
                center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                count += 1
            }
        }

        alertMessage = count > 0
            ? "已添加 \(count) 条本地提醒（到期前 1 天与到期当天 9:00）。"
            : "没有可提醒的有效到期时间（可能已过期或缺少到期日）。"
    }
}
