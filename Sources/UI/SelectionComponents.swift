import SwiftUI

/// 多选模式行首的圆形勾选框。
struct SelectionCheck: View {
    let selected: Bool

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(selected ? Color.accentColor : Color(.tertiaryLabel), lineWidth: 1.5)
                .background(
                    Circle().fill(selected ? Color.accentColor : Color.clear)
                )
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 24, height: 24)
    }
}

/// 非选择模式下，右下角悬浮的「选择」入口。
struct SelectEntryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .overlay(
                Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 3)
    }
}

/// 多选模式底部操作栏：全选 / 分享 / 删除 / 完成。
struct BatchActionBar: View {
    let allSelected: Bool
    let count: Int
    var shareEnabled: Bool = true
    let onToggleAll: () -> Void
    let onShare: () -> Void
    let onDelete: () -> Void
    let onFinish: () -> Void

    var body: some View {
        HStack(spacing: 20) {
            item(
                icon: allSelected ? "checkmark.circle.fill" : "circle",
                title: allSelected ? "取消全选" : "全选",
                enabled: true,
                danger: false,
                action: onToggleAll
            )

            Spacer(minLength: 0)

            item(
                icon: "square.and.arrow.up",
                title: "分享",
                enabled: count > 0 && shareEnabled,
                danger: false,
                action: onShare
            )
            item(
                icon: "trash",
                title: "删除",
                enabled: count > 0,
                danger: true,
                action: onDelete
            )

            Button(action: onFinish) {
                Text("完成")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.bar)
    }

    @ViewBuilder
    private func item(icon: String,
                      title: String,
                      enabled: Bool,
                      danger: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 19))
                Text(title)
                    .font(.caption2)
            }
            .foregroundStyle(
                enabled
                    ? (danger ? Color.red : Color.accentColor)
                    : Color(.tertiaryLabel)
            )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
