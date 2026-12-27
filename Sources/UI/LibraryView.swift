import SwiftUI

/// 底部第 1 个 Tab：资源（收件箱里的 IPA）。
/// 点 IPA 行弹出操作气泡；支持导入、搜索、多选批量签名/分享/删除。
struct LibraryView: View {
    @EnvironmentObject var state: AppState

    @State private var items: [IPALibraryItem] = []
    @State private var path = NavigationPath()
    @State private var searchText = ""
    @State private var importing = false
    @State private var shareURLs: [URL]?

    // 多选
    @State private var selectionMode = false
    @State private var selectedIDs = Set<String>()
    @State private var confirmDelete = false

    // 批量签名结果
    @State private var showBatchDone = false
    @State private var batchDoneCount = 0

    // 行操作气泡
    @State private var activeMenuID: String?
    @State private var cacheCleared = false

    // LiveContainer 兼容：批量签名时是否移除扩展（与签名配置页同一持久化开关）
    @AppStorage("wysign.stripExtensions") private var stripExtensions = false

    private var filtered: [IPALibraryItem] {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return items }
        return items.filter {
            $0.displayName.localizedCaseInsensitiveContains(q)
            || $0.bundleID.localizedCaseInsensitiveContains(q)
            || $0.fileName.localizedCaseInsensitiveContains(q)
        }
    }

    private var allFilteredSelected: Bool {
        !filtered.isEmpty && filtered.allSatisfy { selectedIDs.contains($0.id) }
    }

    private var selectedURLs: [URL] {
        items.filter { selectedIDs.contains($0.id) }.map(\.url)
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if items.isEmpty {
                    emptySection
                } else {
                    ForEach(filtered) { item in
                        row(for: item)
                    }
                }
            }
            // 统一顶部：标题 + 搜索框（隐藏系统导航栏后自行承载）。
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    WYPageHeader("资源") {
                        importButton
                    }
                    searchBar
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                }
                .background(Color(.systemGroupedBackground))
            }
            // 给悬浮操作条预留空间，避免挡住最后一行。
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: 64)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: URL.self) { url in
                SignConfigView(ipaURL: url)
            }
            .onAppear { reload() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                reload()
            }
        }
        // 右下角「选择」入口
        .overlay(alignment: .bottomTrailing) {
            if !selectionMode && !items.isEmpty {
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
        // 多选悬浮胶囊：从右下角「选择」位置缩放展开
        .overlay(alignment: .bottom) {
            if selectionMode {
                FloatingBatchBar(items: [
                    BatchBarItem(
                        id: "all",
                        title: allFilteredSelected ? "取消全选" : "全选",
                        action: toggleSelectAll
                    ),
                    BatchBarItem(
                        id: "sign",
                        title: "签名",
                        enabled: !selectedIDs.isEmpty,
                        action: batchSign
                    ),
                    BatchBarItem(
                        id: "share",
                        title: "分享",
                        enabled: !selectedIDs.isEmpty,
                        action: { shareURLs = selectedURLs }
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
        // 行操作气泡（锚定到被点击的 IPA 行）
        .overlayPreferenceValue(RowAnchorKey.self) { anchors in
            GeometryReader { proxy in
                if let id = activeMenuID,
                   let anchor = anchors[id],
                   let item = items.first(where: { $0.id == id }) {
                    RowActionBubble(
                        title: item.displayName,
                        actions: [
                            BubbleAction(title: "签名") {
                                activeMenuID = nil
                                path.append(item.url)
                            },
                            BubbleAction(title: "分享") {
                                activeMenuID = nil
                                shareURLs = [item.url]
                            },
                            BubbleAction(title: "删除", destructive: true) {
                                activeMenuID = nil
                                delete(item)
                            },
                            BubbleAction(title: "删除缓存", destructive: true) {
                                activeMenuID = nil
                                clearCache()
                            }
                        ],
                        anchor: proxy[anchor],
                        containerSize: proxy.size,
                        onDismiss: { activeMenuID = nil }
                    )
                }
            }
        }
        // 批量/单包签名进度（批量时本页可见）
        .overlay {
            if state.busy {
                VStack(spacing: 10) {
                    ProgressView(value: state.progress).frame(width: 190)
                    Text(state.statusText)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 44)
            }
        }
        .sheet(isPresented: Binding(
            get: { shareURLs != nil },
            set: { if !$0 { shareURLs = nil } }
        )) {
            if let urls = shareURLs { ShareSheet(urls: urls) }
        }
        .confirmationDialog(
            "确认删除选中的 \(selectedIDs.count) 个 IPA？",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("删除 \(selectedIDs.count) 项", role: .destructive) { deleteSelected() }
            Button("取消", role: .cancel) {}
        }
        .alert("批量签名完成", isPresented: $showBatchDone) {
            Button("留在资源页", role: .cancel) {}
            Button("查看已签名") { state.selectedTab = 1 }
        } message: {
            Text("成功签名 \(batchDoneCount) 个 IPA，成品已保存到「已签名」。")
        }
        .alert("缓存已清理", isPresented: $cacheCleared) {
            Button("好的", role: .cancel) {}
        } message: {
            Text("图标缓存与签名临时文件已清除，下次打开会重新提取图标。")
        }
        .onChange(of: selectionMode) { selecting in
            if selecting { activeMenuID = nil }
        }
        .onDisappear { activeMenuID = nil }
        .onChange(of: state.pickedIPA) { url in
            guard let url else { return }
            reload()
            path.append(url)
            state.pickedIPA = nil
        }
    }

    // MARK: - 顶部控件

    private var importButton: some View {
        Button {
            importFile()
        } label: {
            Group {
                if importing {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.primary)
                }
            }
            .frame(width: 40, height: 40)
            .background(Circle().fill(Color(.secondarySystemGroupedBackground)))
            .shadow(color: .black.opacity(0.10), radius: 6, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .disabled(importing)
    }

    private var searchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextField("搜索 App / Bundle ID", text: $searchText)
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

    @ViewBuilder
    private func row(for item: IPALibraryItem) -> some View {
        if selectionMode {
            Button {
                toggle(item.id)
            } label: {
                HStack(spacing: 12) {
                    SelectionCheck(selected: selectedIDs.contains(item.id))
                    LibraryRow(item: item)
                }
            }
            .buttonStyle(.plain)
        } else {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                    activeMenuID = item.id
                }
            } label: {
                LibraryRow(item: item)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .anchorPreference(key: RowAnchorKey.self, value: .bounds) { anchor in
                [item.id: anchor]
            }
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) {
                    delete(item)
                } label: {
                    Label("删除", systemImage: "trash")
                }
                Button {
                    shareURLs = [item.url]
                } label: {
                    Label("分享", systemImage: "square.and.arrow.up")
                }
                .tint(.blue)
            }
        }
    }

    private var emptySection: some View {
        Section {
            VStack(alignment: .center, spacing: 14) {
                Image(systemName: "tray")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text("还没有 IPA")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                Text("点右上角 + 选择 IPA，或在微信/文件 App 里用「用其他应用打开」发到无忧签。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                Button {
                    importFile()
                } label: {
                    ImportIPAButtonLabel()
                }
                .buttonStyle(ImportIPAButtonStyle())
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 30)
        }
    }

    private func toggle(_ id: String) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) }
        else { selectedIDs.insert(id) }
    }

    private func toggleSelectAll() {
        if allFilteredSelected {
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
        selectedURLs.forEach { try? FileManager.default.removeItem(at: $0) }
        exitSelection()
        reload()
    }

    private func batchSign() {
        guard let cert = state.selectedCert else {
            state.errorMessage = "请先在「证书」页导入并选择签名证书"
            return
        }
        let urls = selectedURLs
        exitSelection()
        guard !urls.isEmpty else { return }

        Task {
            let result = await state.signBatch(urls: urls, cert: cert, stripExtensions: stripExtensions)
            if !result.failures.isEmpty {
                state.errorMessage = "成功 \(result.successCount)/\(result.totalCount)。\n" + result.failures.joined(separator: "\n")
            } else if result.successCount > 0 {
                batchDoneCount = result.successCount
                showBatchDone = true
            }
        }
    }

    private func clearCache() {
        state.clearCaches()
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(at: caches.appendingPathComponent("WYIcons"))
        }
        cacheCleared = true
    }

    private func reload() {
        let urls = InboxStore.list(exts: ["ipa"])
        Task.detached {
            let mapped = urls.map { IPALibraryItem(url: $0) }
            await MainActor.run { items = mapped }
        }
    }

    private func importFile() {
        importing = true
        DocumentPicker.present(onImporting: { importing = true }) { result in
            importing = false
            switch result {
            case .success(let url):
                let ext = url.pathExtension.lowercased()
                if ext == "ipa" {
                    reload()
                } else {
                    state.classifyImportedFile(url)
                }
            case .failure(let err):
                if !(err is DocumentPickerCancellation) {
                    state.errorMessage = err.localizedDescription
                }
            }
        }
    }

    private func delete(_ item: IPALibraryItem) {
        try? FileManager.default.removeItem(at: item.url)
        reload()
    }
}

private struct LibraryRow: View {
    let item: IPALibraryItem

    var body: some View {
        HStack(spacing: 12) {
            AppIconView(
                ipaURL: item.url,
                initial: item.initial,
                colorHex: IPALibraryItem.palette[item.tintIndex]
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayName)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text(summaryLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !item.bundleID.isEmpty {
                    Text(item.bundleID)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Text(item.fileName)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }

    private var summaryLine: String {
        var parts: [String] = []
        if !item.version.isEmpty { parts.append("V\(item.version)") }
        parts.append(item.sizeText)
        return parts.joined(separator: " | ")
    }
}

struct AppIconTile: View {
    let initial: String
    let colorHex: String
    var size: CGFloat = 46

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            .fill(Color(hex: colorHex))
            .frame(width: size, height: size)
            .overlay {
                Text(initial)
                    .font(.system(size: size * 0.44, weight: .bold))
                    .foregroundStyle(.white)
            }
    }
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r, g, b: UInt64
        switch hex.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (59, 130, 246)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
    }
}

private struct ImportIPAButtonLabel: View {
    @Environment(\.wysignButtonPressed) private var pressed

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(pressed ? 1.0 : 0.55))
            Text("导入 IPA")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
        }
    }
}

private struct ImportIPAButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.wysignButtonPressed, configuration.isPressed)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                Capsule()
                    .fill(Color(.systemBlue))
                    .brightness(configuration.isPressed ? -0.12 : 0)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct WYButtonPressedKey: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    var wysignButtonPressed: Bool {
        get { self[WYButtonPressedKey.self] }
        set { self[WYButtonPressedKey.self] = newValue }
    }
}
