import SwiftUI

/// 四个主 Tab 统一的顶部大标题栏。
///
/// 资源 / 证书 / 设置原本用系统 navigationTitle（大标题），而已签名页是
/// 自定义标题栏，两者顶部间距与基线不一致。统一用本组件：相同字号、
/// 相同顶部/水平边距，并按中文粗体字形中线与右侧控件对齐，保证四页标题齐平。
struct WYPageHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder private let trailing: () -> Trailing

    init(_ title: String,
         @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .wyHeaderCenter, spacing: 10) {
            Text(title)
                .font(.system(size: 34, weight: .bold))
                .alignmentGuide(.wyHeaderCenter) { d in
                    // 中文粗体视觉中线约在基线上方 0.38em。
                    d[.lastTextBaseline] - 34 * 0.38
                }

            Spacer(minLength: 0)

            trailing()
                .alignmentGuide(.wyHeaderCenter) { d in
                    d[VerticalAlignment.center]
                }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(Color(.systemGroupedBackground))
    }
}

extension VerticalAlignment {
    struct WYHeaderCenterKey: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat {
            context[VerticalAlignment.center]
        }
    }

    static let wyHeaderCenter = VerticalAlignment(WYHeaderCenterKey.self)
}
