import AppKit
import DiscordEditorCore
import SwiftUI

// MARK: - Sidebar

struct SidebarView: View {
    @Environment(EditorDocumentStore.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                NeutralSegmentedControl(selection: $store.sidebarTab,
                                        options: SidebarTab.allCases.map { ($0, $0.label) },
                                        segmentWidth: 76, height: 26, fontSize: 12)

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.secondary)
                    TextField("検索", text: $store.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    if !store.searchQuery.isEmpty {
                        Button { store.searchQuery = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 2) {
                    let items = store.visibleItems
                    if items.isEmpty {
                        Text(store.searchQuery.isEmpty ? "まだありません" : "見つかりません")
                            .font(.callout).foregroundStyle(.secondary)
                            .padding(.top, 24)
                    }
                    ForEach(items) { item in
                        SidebarRow(item: item, isActive: item.id == store.activeItemID)
                            .onTapGesture { store.open(item.id) }
                            .contextMenu { contextMenu(for: item) }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }

            Divider()
            HStack(spacing: 6) {
                Button { store.createNewItem() } label: {
                    Label("新規", systemImage: "plus").font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderless)
                .help(store.sidebarTab == .drafts ? "新しい下書き" : "新しい定型文")
                Spacer()
                if store.sidebarTab == .templates, let active = store.activeItem, active.kind == .template {
                    Button { store.createDraft(fromTemplate: active.id) } label: {
                        Label("この定型文から下書き", systemImage: "doc.badge.plus").font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.borderless)
                    .help("定型文から新規下書きを作成")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
        }
        .background(.bar)
        .alert("名前を変更", isPresented: Binding(get: { store.renamingItemID != nil }, set: { if !$0 { store.renamingItemID = nil } })) {
            TextField("タイトル", text: $store.renameText)
            Button("変更") { store.commitRename() }
            Button("キャンセル", role: .cancel) { store.renamingItemID = nil }
        }
        .sheet(item: $store.pendingDeleteItem) { item in
            DeleteConfirmationSheet(item: item)
                .environment(store)
        }
    }

    @ViewBuilder
    private func contextMenu(for item: LibraryEntry) -> some View {
        if item.kind == .template {
            Button("定型文から新規下書きを作成") { store.createDraft(fromTemplate: item.id) }
            Divider()
        }
        Button(item.pinned ? "ピン留めを外す" : "ピン留め") { store.togglePinned(item.id) }
        Button("複製") { store.duplicate(item.id) }
        Button("名前を変更…") { store.beginRename(item.id) }
        Divider()
        Button("削除…", role: .destructive) { store.requestDelete(item.id) }
    }
}

/// Custom delete confirmation. Replaces `.confirmationDialog`, whose system destructive button
/// rendered as a clashing red-on-glass pill on macOS 27.
struct DeleteConfirmationSheet: View {
    @Environment(EditorDocumentStore.self) private var store
    let item: LibraryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("「\(item.title)」を削除しますか？")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text("この操作は取り消せません。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 6)
            HStack(spacing: 8) {
                Spacer()
                Button("キャンセル") { store.cancelDelete() }
                    .buttonStyle(SecondaryDialogButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button("削除") { store.confirmDelete() }
                    .buttonStyle(DestructiveButtonStyle())
            }
            .padding(.top, 20)
        }
        .padding(20)
        .frame(width: 340, alignment: .leading)
    }
}

struct SidebarRow: View {
    let item: LibraryEntry
    let isActive: Bool
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                if item.pinned {
                    Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(isActive ? Color.white.opacity(0.9) : Color.orange)
                }
                Text(item.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Text(dateLabel).font(.system(size: 10)).foregroundStyle(isActive ? Color.white.opacity(0.75) : Color.secondary)
            }
            Text(snippet).font(.system(size: 11)).lineLimit(2)
                .foregroundStyle(isActive ? Color.white.opacity(0.8) : Color.secondary)
        }
        .padding(.horizontal, 9).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(isActive ? Color.white : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isActive ? Color.blurple : (hovering ? Color.primary.opacity(0.06) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var snippet: String {
        let plain = ANSIParser.stripped(item.content)
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("```") }
            .prefix(2)
            .joined(separator: " ")
        return plain.isEmpty ? "（空）" : plain
    }

    private var dateLabel: String {
        item.updatedAt.formatted(.dateTime.month(.defaultDigits).day().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }
}

// MARK: - Bottom bar

struct CounterBar: View {
    @Environment(EditorDocumentStore.self) private var store
    var compact = false

    var body: some View {
        @Bindable var store = store
        let count = store.characterCount
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule().fill(color(count.status))
                        .frame(width: max(4, min(1, count.fraction) * (compact ? 70 : 110)))
                }
                .frame(width: compact ? 70 : 110, height: 5)
                Text(count.display)
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(count.status == .normal ? Color.primary : color(count.status))
                if !compact {
                    Text(statusText(count))
                        .font(.system(size: 11))
                        .foregroundStyle(count.status == .over ? color(.over) : Color.secondary)
                }
            }
            NeutralSegmentedControl(selection: $store.limit,
                                    options: [(MessageLimit.standard, "通常"), (MessageLimit.nitro, "Nitro")],
                                    segmentWidth: 50, height: 24)
            .help("文字数の上限：通常 2,000 / Nitro 4,000")

            Spacer()

            if !compact {
                Text("⌘⇧C").font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
            }
            Button {
                store.copyToClipboard()
            } label: {
                Label("Discord用にコピー", systemImage: "doc.on.doc.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .foregroundStyle(.white)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.blurple))
            }
            .buttonStyle(.plain)
            .help("Discord Markdown をクリップボードへコピー（⌘⇧C）")
        }
        .padding(.horizontal, 14)
        .frame(height: compact ? 42 : 46)
    }

    private func color(_ status: CharacterLimitStatus) -> Color {
        switch status {
        case .normal: Color.blurple
        case .warning: Color(hex: 0xF0B232)
        case .over: Color(hex: 0xF23F43)
        }
    }

    private func statusText(_ count: CharacterCount) -> String {
        if count.remaining >= 0 { return "残り \(count.remaining.formatted()) 文字" }
        return "上限を \((-count.remaining).formatted()) 文字超えています"
    }
}

// MARK: - Pane headers

struct PaneHeader<Trailing: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage).font(.system(size: 10, weight: .semibold))
            Text(title).font(.system(size: 11, weight: .semibold))
            Spacer()
            trailing()
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 28)
    }
}

struct PreviewThemePicker: View {
    @Environment(EditorDocumentStore.self) private var store

    var body: some View {
        @Bindable var store = store
        NeutralSegmentedControl(selection: $store.previewTheme,
                                options: PreviewTheme.allCases.map { ($0, $0.label) },
                                segmentWidth: 44, height: 22, fontSize: 11)
    }
}

/// Editor + live preview split used by both window modes.
struct EditorPreviewSplit: View {
    @Environment(EditorDocumentStore.self) private var store
    let surface: EditorSurface
    var compact = false

    private var quickSettingsBinding: Binding<Bool> {
        Binding(get: { compact && store.showSettings && store.activeSurface == surface },
                set: { if !$0 { store.showSettings = false } })
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                PaneHeader(title: "Markdown", systemImage: "chevron.left.forwardslash.chevron.right") {
                    if store.isComposing {
                        Text("変換中…").font(.system(size: 10)).foregroundStyle(.orange)
                    } else if let title = store.activeItem?.title, !compact {
                        Text(title).font(.system(size: 11)).lineLimit(1)
                    }
                }
                Divider()
                EditorTextView(store: store, surface: surface, fontSize: compact ? 13 : 14)
            }
            .frame(maxWidth: .infinity)
            Divider()
            VStack(spacing: 0) {
                PaneHeader(title: "Discord プレビュー", systemImage: "eye") {
                    PreviewThemePicker()
                }
                // The quick panel has no gear button, so its profile popover hangs off the preview header.
                .popover(isPresented: quickSettingsBinding, arrowEdge: .bottom) {
                    SettingsPopoverView().environment(store)
                }
                Divider()
                DiscordPreviewView(store: store, surface: surface, baseSize: compact ? 14 : 15)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Main window

struct MainEditorView: View {
    @Environment(EditorDocumentStore.self) private var store

    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 0) {
                if store.sidebarVisible {
                    SidebarView()
                        .frame(width: 252)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Divider()
                }
                VStack(spacing: 0) {
                    FormattingToolbar(surface: .main)
                    Divider()
                    EditorPreviewSplit(surface: .main)
                    Divider()
                    CounterBar()
                }
            }
            if let toast = store.toast {
                ToastView(message: toast)
                    .padding(.bottom, 60)
                    .id(toast.id)
            }
            if store.showCheatsheet {
                CheatsheetView()
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.toast)
        .frame(minWidth: 860, minHeight: 520)
    }
}

// MARK: - Quick-Compose panel

struct QuickComposeView: View {
    @Environment(EditorDocumentStore.self) private var store

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.blurple).frame(width: 22, height: 22)
                        Image(systemName: "text.bubble.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text("クイック作成").font(.system(size: 13, weight: .semibold))
                        Text(store.activeItem?.title ?? "下書き").font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text("⌘⇧D").font(.system(size: 10.5, design: .rounded)).foregroundStyle(.secondary)
                    Button {
                        store.openMainWindow?()
                    } label: {
                        Label("通常ウィンドウで開く", systemImage: "macwindow")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.leading, 78) // clear the traffic lights
                .padding(.trailing, 12)
                .frame(height: 44)
                .background(.ultraThinMaterial)
                Divider()
                FormattingToolbar(surface: .quick, compact: true)
                Divider()
                EditorPreviewSplit(surface: .quick, compact: true)
                Divider()
                CounterBar(compact: true)
            }
            if let toast = store.toast {
                ToastView(message: toast).padding(.bottom, 52).id(toast.id)
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.toast)
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 600, minHeight: 400)
    }
}
