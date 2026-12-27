import SwiftUI

struct SignedListView: View {
    @EnvironmentObject var state: AppState
    @ObservedObject private var r2 = R2ConfigStore.shared

    @State private var shareURLs: [URL]?
    @State private var searchText = ""

    // 多选
    @State private var selectionMode = false
    @State private var selectedIDs = Set<UUID>()
    @State private var confirmDelete = false

    // 行操作气泡 / 详情
    @State private var activeMenuID: String?
    @State private var detail: SignedRecord?

    private var filtered: [SignedRecord] {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return state.signed }
        return state.signed.filter {
            $0.title.localizedCaseInsensitiveContains(q)
            || $0.bundleID.localizedCaseInsensitiveContains(q)
            || $0.ipaFileName.localizedCaseInsensitiveContains(q)
            || $0.certAlias.localizedCaseInsensitiveContains(q)
        }
    }

    private var allSelected: Bool {
        !filtered.isEmpty && filtered.allSatisfy { selectedIDs.contains($0.id) }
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
                    } else if filtered.isEmpty {
                        noMatchView
                    } else {
                        ForEach(filtered) { rec in
                            row(for: rec)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    WYPageHeader("已签名") {
                        countBadge
                    }
                    searchBar
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                }
                .background(Color(.systemGroupedBackground))
            }
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: 64)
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
            .sheet(item: $detail) { rec in
                SignedDetailView(record: rec, ipaURL: state.signedIPAURL(rec))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !selectionMode && !state.signed.isEmpty {
                SelectEntryButton(title: "选择") {
                    activeMenuID = nil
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
        // 行操作气泡
        .overlayPreferenceValue(RowAnchorKey.self) { anchors in
            GeometryReader { proxy in
                if let id = activeMenuID,
                   let anchor = anchors[id],
                   let rec = state.signed.first(where: { $0.id.uuidString == id }) {
                    RowActionBubble(
                        title: rec.title,
                        actions: [
                            BubbleAction(title: "安装") {
                                activeMenuID = nil
                                Task { await state.publishAndInstall(rec) }
                            },
                            BubbleAction(title: "详情") {
                                activeMenuID = nil
                                detail = rec
                            },
                            BubbleAction(title: "分享") {
                                activeMenuID = nil
                                share(rec)
                            },
                            BubbleAction(title: "删除", destructive: true) {
                                activeMenuID = nil
                                state.deleteSigned(rec)
                            }
                        ],
                        anchor: proxy[anchor],
                        containerSize: proxy.size,
                        onDismiss: { activeMenuID = nil }
                    )
                }
            }
        }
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
        .onChange(of: selectionMode) { selecting in
            if selecting { activeMenuID = nil }
        }
        .onDisappear { activeMenuID = nil }
    }

    // MARK: - 顶部控件

    @ViewBuilder
    private var countBadge: some View {
        if !state.signed.isEmpty {
            Text("\(state.signed.count)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(minWidth: 22, minHeight: 22)
                .padding(.horizontal, 7)
                .background(Capsule().fill(Color(.secondarySystemFill)))
        }
    }

    private var searchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextField("搜索应用 / Bundle ID", text: $searchText)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Color(.secondarySystemFill))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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

    private var noMatchView: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("没有匹配的成品").font(.headline)
            Text("换个应用名、Bundle ID 或证书名试试")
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
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                    activeMenuID = rec.id.uuidString
                }
            } label: {
                SignedRow(record: rec,
                          ipaURL: state.signedIPAURL(rec),
                          showsTrailingShare: false)
            }
            .buttonStyle(.plain)
            .anchorPreference(key: RowAnchorKey.self, value: .bounds) { anchor in
                [rec.id.uuidString: anchor]
            }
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
            filtered.forEach { selectedIDs.remove($0.id) }
        } else {
            filtered.forEach { selectedIDs.insert($0.id) }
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

// MARK: - 成品详情

struct SignedDetailView: View {
    let record: SignedRecord
    let ipaURL: URL

    @Environment(\.dismiss) private var dismiss

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    private var fileSizeText: String {
        guard let size = try? ipaURL.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            return "—"
        }
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("应用") {
                    DetailRow(key: "名称", value: record.title)
                    DetailRow(key: "版本", value: record.version.isEmpty ? "—" : record.version)
                    DetailRow(key: "Bundle ID", value: record.bundleID, monospaced: true)
                }
                Section("签名") {
                    DetailRow(key: "证书", value: record.certAlias)
                    DetailRow(key: "签名时间",
                              value: Self.dateFormatter.string(from: record.signedAt))
                    DetailRow(key: "时间提示", value: record.expireHint)
                }
                Section("文件") {
                    DetailRow(key: "文件名", value: record.ipaFileName, monospaced: true)
                    DetailRow(key: "大小", value: fileSizeText)
                }

                BariStoreDetailSection(record: record, ipaURL: ipaURL)
            }
            .navigationTitle("签名详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

private struct DetailRow: View {
    let key: String
    let value: String
    var monospaced: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(key)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            Spacer(minLength: 8)
            Text(value.isEmpty ? "—" : value)
                .font(monospaced ? .caption : .subheadline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
    }
}
