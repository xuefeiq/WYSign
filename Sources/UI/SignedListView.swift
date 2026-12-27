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
                    withAnimation(.easeInOut(duration: 0.15)) { selectionMode = true }
                }
                .padding(.trailing, 20)
                .padding(.bottom, 12)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selectionMode {
                BatchActionBar(
                    allSelected: allSelected,
                    count: selectedIDs.count,
                    onToggleAll: toggleSelectAll,
                    onShare: shareSelected,
                    onDelete: { confirmDelete = true },
                    onFinish: exitSelection
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .toolbar(selectionMode ? .hidden : .visible, for: .tabBar)
        .animation(.easeInOut(duration: 0.15), value: selectionMode)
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

    // MARK: - 标题（数量在右，仅有成品时显示）

    private var titleBar: some View {
        HStack(alignment: .center) {
            Text("已签名")
                .font(.system(size: 34, weight: .bold))
            Spacer()
            if !state.signed.isEmpty {
                Text("\(state.signed.count)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color(.secondarySystemFill)))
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
                    SignedRow(record: rec, ipaURL: state.signedIPAURL(rec))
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
        selectionMode = false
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
                    Image(systemName: "square.and.arrow.up")
                        .foregroundStyle(.tint)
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
