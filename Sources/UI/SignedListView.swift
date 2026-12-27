import SwiftUI

struct SignedListView: View {
    @EnvironmentObject var state: AppState
    @ObservedObject private var r2 = R2ConfigStore.shared

    @State private var shareURLs: [URL]?

    // 多选
    @State private var selectionMode = false
    @State private var selectedIDs = Set<UUID>()
    @State private var confirmDelete = false

    private var allSelected: Bool {
        !state.signed.isEmpty && state.signed.allSatisfy { selectedIDs.contains($0.id) }
    }

    private var selectedRecords: [SignedRecord] {
        state.signed.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if state.signed.isEmpty {
                        emptyView
                    } else {
                        ForEach(state.signed) { rec in
                            row(for: rec)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: 64)
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                titleBar
            }
            .overlay {
                if state.busy {
                    VStack(spacing: 8) {
                        ProgressView(value: state.progress).frame(width: 160)
                        Text(state.statusText).font(.footnote)
                    }
                    .padding()
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .overlay(alignment: .bottomTrailing) {
            if !selectionMode && !state.signed.isEmpty {
                SelectEntryButton(title: "选择") {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        selectionMode = true
                    }
                }
                .padding(.trailing, 18)
                .padding(.bottom, 10)
                .transition(.scale(scale: 0.85, anchor: .bottomTrailing).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if selectionMode {
                FloatingBatchBar(items: [
                    BatchBarItem(
                        id: "all",
                        title: allSelected ? "取消全选" : "全选",
                        action: toggleSelectAll
                    ),
                    BatchBarItem(
                        id: "share",
                        title: "分享",
                        enabled: !selectedIDs.isEmpty,
                        action: shareSelected
                    ),
                    BatchBarItem(
                        id: "delete",
                        title: "删除",
                        role: .danger,
                        enabled: !selectedIDs.isEmpty,
                        action: { confirmDelete = true }
                    ),
                    BatchBarItem(id: "done", title: "完成", role: .primary, action: exitSelection)
                ])
                .padding(.bottom, 8)
                .transition(.scale(scale: 0.82, anchor: .bottomTrailing).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: selectionMode)
        .sheet(isPresented: Binding(
            get: { shareURLs != nil },
            set: { if !$0 { shareURLs = nil } }
        )) {
            if let urls = shareURLs {
                ShareSheet(urls: urls)
            }
        }
        .confirmationDialog(
            "确认删除选中的 \(selectedIDs.count) 个成品？",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("删除 \(selectedIDs.count) 项", role: .destructive) { deleteSelected() }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - 标题（数量在右，仅有成品时显示；按中文字形中线对齐）

    private let titleSize: CGFloat = 34

    private var titleBar: some View {
        HStack(alignment: .wyTitleCenter, spacing: 10) {
            Text("已签名")
                .font(.system(size: titleSize, weight: .bold))
                .alignmentGuide(.wyTitleCenter) { d in
                    // 中文粗体字形视觉中线约在基线上方 0.38em，
                    // 比直接对齐行盒几何中心更准。
                    d[.lastTextBaseline] - titleSize * 0.38
                }

            Spacer(minLength: 0)

            if !state.signed.isEmpty {
                Text("\(state.signed.count)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 22, minHeight: 22)
                    .padding(.horizontal, 7)
                    .background(Capsule().fill(Color(.secondarySystemFill)))
                    .alignmentGuide(.wyTitleCenter) { d in
                        d[VerticalAlignment.center]
                    }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .background(Color(.systemGroupedBackground))
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "shippingbox")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("还没有签过包").font(.headline)
            Text("到「资源」页点一个 IPA，配置后开始签名")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    @ViewBuilder
    private func row(for rec: SignedRecord) -> some View {
        if selectionMode {
            Button {
                toggle(rec.id)
            } label: {
                HStack(spacing: 12) {
                    SelectionCheck(selected: selectedIDs.contains(rec.id))
                    SignedRow(record: rec,
                              ipaURL: state.signedIPAURL(rec),
                              showsTrailingShare: false)
                }
            }
            .buttonStyle(.plain)
        } else {
            SignedRow(record: rec, ipaURL: state.signedIPAURL(rec))
                .contentShape(Rectangle())
                .onTapGesture { share(rec) }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        state.deleteSigned(rec)
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                    Button {
                        share(rec)
                    } label: {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                    .tint(.blue)
                    if r2.isConfigured {
                        Button {
                            Task { await state.publishAndInstall(rec) }
                        } label: {
                            Label("在线安装", systemImage: "icloud.and.arrow.down")
                        }
                        .tint(.green)
                    }
                }
        }
    }

    // MARK: - 多选动作

    private func toggle(_ id: UUID) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) }
        else { selectedIDs.insert(id) }
    }

    private func toggleSelectAll() {
        if allSelected {
            selectedIDs.removeAll()
        } else {
            selectedIDs = Set(state.signed.map(\.id))
        }
    }

    private func exitSelection() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            selectionMode = false
        }
        selectedIDs.removeAll()
    }

    private func deleteSelected() {
        selectedRecords.forEach { state.deleteSigned($0) }
        exitSelection()
    }

    private func shareSelected() {
        let urls = selectedRecords
            .map { state.signedIPAURL($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !urls.isEmpty else {
            state.errorMessage = "选中的成品文件已丢失，请重新签名"
            return
        }
        shareURLs = urls
    }

    private func share(_ rec: SignedRecord) {
        let url = state.signedIPAURL(rec)
        guard FileManager.default.fileExists(atPath: url.path) else {
            state.errorMessage = "成品文件已丢失，请重新签名"
            return
        }
        shareURLs = [url]
    }
}

struct SignedRow: View {
    let record: SignedRecord
    let ipaURL: URL
    var showsTrailingShare: Bool = true

    private var initial: String {
        let name = record.title.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "?" : String(name.prefix(1)).uppercased()
    }

    private var colorHex: String {
        IPALibraryItem.palette[abs(record.title.hashValue) % IPALibraryItem.palette.count]
    }

    var body: some View {
        HStack(spacing: 12) {
            AppIconView(
                ipaURL: ipaURL,
                initial: initial,
                colorHex: colorHex,
                size: 44
            )
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(record.title).font(.headline)
                    Spacer()
                    if showsTrailingShare {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(.tint)
                    }
                }
                Text(record.bundleID)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                HStack(spacing: 10) {
                    Text("v\(record.version)")
                    Text(record.certAlias)
                    Text(record.expireHint)
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// 标题与右侧数量胶囊按视觉中线对齐用。
private struct WYTitleCenterKey: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> CGFloat {
        context[VerticalAlignment.center]
    }
}

extension VerticalAlignment {
    static let wyTitleCenter = VerticalAlignment(WYTitleCenterKey.self)
}
