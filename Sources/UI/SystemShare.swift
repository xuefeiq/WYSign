import UIKit

/// 不依赖 SwiftUI sheet 的顶层系统分享：
/// 直接在当前最上层控制器弹出 UIActivityViewController，
/// 供证书导出、详情页快速分享等场景一行调用。
enum SystemShare {
    static func present(_ urls: [URL]) {
        let valid = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !valid.isEmpty else { return }

        let activity = UIActivityViewController(activityItems: valid, applicationActivities: nil)
        guard let top = topViewController() else { return }

        if let popover = activity.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(
                x: top.view.bounds.midX,
                y: top.view.bounds.maxY - 44,
                width: 0,
                height: 0
            )
            popover.permittedArrowDirections = []
        }
        top.present(activity, animated: true)
    }

    /// 找到当前前台场景最上层的 presentedViewController。
    static func topViewController(base: UIViewController? = nil) -> UIViewController? {
        let root: UIViewController?
        if let base {
            root = base
        } else {
            let scenes = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
            let keyWindow = scenes
                .flatMap { $0.windows }
                .first { $0.isKeyWindow }
                ?? scenes.flatMap { $0.windows }.first
            root = keyWindow?.rootViewController
        }

        guard var vc = root else { return nil }
        while let presented = vc.presentedViewController {
            vc = presented
        }
        return vc
    }
}

/// 证书文件导出：把 p12 与描述文件一起交给系统分享（存「文件」/ AirDrop）。
/// BariStore / SideStore / LiveContainer 均可从「文件」导入标准 p12 + mobileprovision。
enum CertExport {
    static func fileURLs(_ cert: CertBundle) -> [URL] {
        let base = AppPaths.certs
        return [
            cert.p12URL(in: base),
            cert.profileURL(in: base)
        ].filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func share(_ cert: CertBundle) {
        SystemShare.present(fileURLs(cert))
    }
}
