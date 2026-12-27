import SwiftUI

/// 行操作气泡里的一个按钮。
struct BubbleAction: Identifiable {
    let id = UUID()
    let title: String
    var destructive: Bool = false
    let handler: () -> Void
}

/// 记录每一行在全局坐标中的锚点；key 由各页面约定
/// （资源用 IPA 路径，已签名用 record.uuidString）。
struct RowAnchorKey: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>],
                      nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// 指向被点击行的悬浮操作卡片（顶部/底部带小三角），对标全能签。
struct RowActionBubble: View {
    let title: String?
    let actions: [BubbleAction]
    /// 被锚定行在本层 GeometryReader 坐标系中的矩形。
    let anchor: CGRect
    let containerSize: CGSize
    let onDismiss: () -> Void

    private let width: CGFloat = 272
    private let edge: CGFloat = 12
    private let corner: CGFloat = 24
    private let arrowH: CGFloat = 11
    private let arrowW: CGFloat = 26

    @State private var height: CGFloat

    init(title: String?,
         actions: [BubbleAction],
         anchor: CGRect,
         containerSize: CGSize,
         onDismiss: @escaping () -> Void) {
        self.title = title
        self.actions = actions
        self.anchor = anchor
        self.containerSize = containerSize
        self.onDismiss = onDismiss

        let hasTitle = (title?.isEmpty == false)
        let titleH: CGFloat = hasTitle ? 26 : 0
        let titleGap: CGFloat = hasTitle ? 14 : 0
        let buttonsH = CGFloat(actions.count) * 54
            + CGFloat(max(0, actions.count - 1)) * 12
        // 卡片上下 padding 16*2 + 箭头高度。
        _height = State(initialValue: 32 + titleH + titleGap + buttonsH + 11)
    }

    var body: some View {
        let minX = bubbleMinX
        let arrowX = clampArrow(anchor.midX - minX)
        let below = preferBelow

        ZStack(alignment: .topLeading) {
            // 透明遮罩：拦截外部点击以关闭，不压暗背景（贴近竞品）。
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { close() }

            VStack(spacing: 0) {
                if below { arrow(pointingUp: true, x: arrowX) }
                card
                if !below { arrow(pointingUp: false, x: arrowX) }
            }
            .frame(width: width)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: BubbleHeightKey.self,
                                           value: geo.size.height)
                }
            )
            .onPreferenceChange(BubbleHeightKey.self) { h in
                if h > 0 { height = h }
            }
            .position(x: minX + width / 2, y: centerY(below: below))
            .transition(
                .scale(scale: 0.94,
                       anchor: UnitPoint(x: arrowX / width, y: below ? 0 : 1))
                .combined(with: .opacity)
            )
        }
    }

    private var card: some View {
        VStack(spacing: 12) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.system(size: 20, weight: .semibold))
                    .lineLimit(1)
                    .padding(.bottom, 2)
            }
            ForEach(actions) { action in
                Button {
                    action.handler()
                } label: {
                    Text(action.title)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(action.destructive ? Color.red : Color.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color(.secondarySystemFill))
                        )
                        .contentShape(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(Color(.systemBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 22, x: 0, y: 10)
    }

    private func arrow(pointingUp: Bool, x: CGFloat) -> some View {
        Color.clear
            .frame(width: width, height: arrowH)
            .overlay(alignment: .topLeading) {
                BubbleTriangle()
                    .fill(Color(.systemBackground))
                    .frame(width: arrowW, height: arrowH)
                    .rotationEffect(.degrees(pointingUp ? 0 : 180))
                    .offset(x: x - arrowW / 2)
            }
    }

    private func close() {
        withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) {
            onDismiss()
        }
    }

    // MARK: - 定位计算

    private var bubbleMinX: CGFloat {
        // 卡片始终相对屏幕水平居中；小三角再按被点行的实际位置偏移，
        // 避免行内容未撑满时把整卡带到屏幕一侧。
        let centered = (containerSize.width - width) / 2
        let maxX = max(edge, containerSize.width - width - edge)
        return min(max(edge, centered), maxX)
    }

    private func clampArrow(_ x: CGFloat) -> CGFloat {
        min(max(x, corner), width - corner)
    }

    private var preferBelow: Bool {
        let spaceBelow = containerSize.height - anchor.maxY
        let spaceAbove = anchor.minY
        let needed = height + edge
        if spaceBelow >= needed { return true }
        if spaceAbove >= needed { return false }
        return spaceBelow >= spaceAbove
    }

    private func centerY(below: Bool) -> CGFloat {
        if below {
            // 箭头尖略微贴住行底。
            return anchor.maxY - 2 + height / 2
        } else {
            return anchor.minY + 2 - height / 2
        }
    }
}

private struct BubbleHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let n = nextValue()
        if n > 0 { value = n }
    }
}

private struct BubbleTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
