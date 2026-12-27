import Foundation

/// 批量签名结束后的汇总结果。
struct BatchSignResult: Sendable {
    let successCount: Int
    let failures: [String]

    var totalCount: Int { successCount + failures.count }
}
