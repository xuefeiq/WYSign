import SwiftUI

/// 多选模式行首的圆形勾选框。
struct SelectionCheck: View {
    let selected: Bool

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(selected ? Color.accentColor : Color.accentColor, lineWidth: 1.6)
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

/// 底部悬浮胶囊操作条上的一个文字项。
struct BatchBarItem: Identifiable {
    enum Role {
        case normal
        case primary
        case danger
    }

    let id: String
    let title: String
    var role: Role = .normal
    var enabled: Bool = true
    let action: () -> Void
}

/// 对标全能签的悬浮圆角胶囊操作条：纯文字均分，浮在 TabBar 上方。
struct FloatingBatchBar: View {
    let items: [BatchBarItem]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                Button(action: item.action) {
                    Text(item.title)
                        .font(.system(size: 16, weight: item.role == .primary ? .bold : .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .foregroundStyle(color(for: item))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!item.enabled)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.12), radius: 14, x: 0, y: 5)
        .padding(.horizontal, 14)
    }

    private func color(for item: BatchBarItem) -> Color {
        guard item.enabled else { return Color(.tertiaryLabel) }
        switch item.role {
        case .danger: return .red
        case .normal, .primary: return .accentColor
        }
    }
}
