import Foundation
import UIKit

/// BariStore / a-Shell / LiveContainer 互操作常量与链接构造。
///
/// 说明（来自 BariStore 官方文档）：
/// - BariStore 跑在 a-Shell（或 a-Shell mini）里，自身不占免费账号 3 个 App 槽位；
/// - `ashell://baristore open ipa <https-url>` 只接受 http(s) 地址，不能直接传沙盒文件；
///   因此本地 IPA 要么先上传到公网（R2），要么走系统分享存到「文件」后在 BariStore 内 Add IPA；
/// - `baristore refresh` 只续签描述文件（profile），不重传重装 App。
enum BariStoreLinks {
    /// a-Shell 内安装 BariStore 的命令。
    static let installCommand = "curl -fsSL https://barismd.github.io/BariStore/install.sh | sh"

    /// 后台刷新全部 App 描述文件的命令（快捷指令「Execute Command」使用）。
    static let refreshCommand = "baristore refresh"

    /// Clash Mi 回环 VPN 订阅（LocalDevVPN 也可，二选一）。
    static let loopbackSubscription = "https://barismd.github.io/BariStore/loopback.yaml"

    static let shortcutsURL = "shortcuts://"

    /// a-Shell mini（App Store）。
    static let aShellMiniAppStore = "https://apps.apple.com/app/id1543537943"

    /// LocalDevVPN（App Store）。
    static let localDevVPNAppStore = "https://apps.apple.com/app/id6755608044"

    /// 把整条 a-Shell 命令做百分号编码。
    /// 官网示例会把空格、`:`、`/` 一并编码，仅保留字母数字与 `.-_~`。
    static func commandURL(_ command: String, scheme: String) -> URL? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: ".-_~")
        guard let encoded = command.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return URL(string: "\(scheme)://\(encoded)")
    }
}

/// 把已签名 IPA 经 R2 上传后，用 `ashell(s)://baristore open ipa ...` 拉起 BariStore。
@MainActor
enum BariStoreSender {
    enum SendError: LocalizedError {
        case notConfigured
        case missingFile
        case invalidPublicURL
        case openFailed

        var errorDescription: String? {
            switch self {
            case .notConfigured:
                return "还没配置 R2 公网分发。可改用「分享 IPA」存到「文件」，再在 BariStore 里 Add IPA；或到「设置 → 公网安装」配置后一键发送。"
            case .missingFile:
                return "成品文件已丢失，请重新签名。"
            case .invalidPublicURL:
                return "R2 公开域名或对象地址无效，请检查「设置 → 公网安装」里的公开访问域名。"
            case .openFailed:
                return "IPA 已上传，但未能拉起 BariStore。请确认已安装 a-Shell mini 与 BariStore；也可改用分享存文件。"
            }
        }
    }

    /// 上传成品到 `baristore/<record-id>/app.ipa` 并唤起 BariStore 导入。
    /// - Parameter progress: 上传进度 0...1。
    /// - Returns: 是否成功拉起 a-Shell/BariStore。
    static func send(
        record: SignedRecord,
        ipaURL: URL,
        progress: @escaping (Double) -> Void
    ) async throws -> Bool {
        guard FileManager.default.fileExists(atPath: ipaURL.path) else {
            throw SendError.missingFile
        }

        let config = R2ConfigStore.shared
        guard config.isConfigured, let uploader = config.makeUploader() else {
            throw SendError.notConfigured
        }

        let key = "baristore/\(record.id.uuidString)/app.ipa"
        try await uploader.uploadFile(
            ipaURL,
            key: key,
            contentType: "application/octet-stream",
            progress: progress
        )

        guard let publicURL = config.publicURL(for: key) else {
            throw SendError.invalidPublicURL
        }

        return await openIPA(publicURL)
    }

    /// 用 a-Shell mini 优先，未安装时回退完整 a-Shell。
    static func openIPA(_ publicURL: URL) async -> Bool {
        let command = "baristore open ipa \(publicURL.absoluteString)"
        for scheme in ["ashellmini", "ashell"] {
            guard let url = BariStoreLinks.commandURL(command, scheme: scheme) else { continue }
            if await UIApplication.shared.open(url) {
                return true
            }
        }
        return false
    }
}
