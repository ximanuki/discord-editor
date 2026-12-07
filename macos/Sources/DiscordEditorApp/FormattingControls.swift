import AppKit
import DiscordEditorCore
import SwiftUI

/// A compact toggle button used by both the top toolbar and the floating selection bar.
struct FormatButton<Label: View>: View {
    let help: String
    var isActive = false
    var width: CGFloat = 28
    var height: CGFloat = 26
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label()
                .frame(width: width, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isActive ? Color.white : Color.primary.opacity(0.85))
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isActive ? Color.blurple : (hovering ? Color.primary.opacity(0.09) : Color.clear))
        )
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// Labels for inline styles rendered with the style they represent.
struct InlineStyleGlyph: View {
    let style: InlineStyle

    var body: some View {
        switch style {
        case .bold: Text("B").font(.system(size: 13, weight: .heavy))
        case .italic: Text("I").font(.system(size: 13, weight: .semibold, design: .serif)).italic()
        case .underline: Text("U").font(.system(size: 13, weight: .semibold)).underline()
        case .strikethrough: Text("S").font(.system(size: 13, weight: .semibold)).strikethrough()
        case .spoiler: Text("伏").font(.system(size: 12, weight: .bold))
        case .code: Image(systemName: "chevron.left.forwardslash.chevron.right").font(.system(size: 11, weight: .semibold))
        }
    }
}

private func shortcutHelp(_ title: String, _ id: String) -> String {
    if let spec = Shortcuts.spec(id) { return "\(title)  \(spec.display)" }
    return title
}

private let inlineShortcutIDs: [InlineStyle: String] = [
    .bold: "bold", .italic: "italic", .underline: "underline", .strikethrough: "strike", .spoiler: "spoiler", .code: "code",
]

/// The pill shown directly above a drag selection.
/// Where the floating bar's pointer caret sits; updated by the editor coordinator on every placement.
@MainActor @Observable
final class FloatingBarPointer {
    /// Horizontal offset of the caret tip from the pill's centre.
    var offset: CGFloat = 0
    /// True when the bar sits above the selection (caret points down).
    var pointsDown = true
}

/// Pill outline with a small pointer caret on its bottom (or top) edge, as one continuous path.
struct PointerPillShape: Shape {
    var caretOffset: CGFloat
    var pointsDown: Bool
    var radius: CGFloat = 9
    var caretWidth: CGFloat = 8
    var caretHeight: CGFloat = 5

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.height / 2)
        let half = caretWidth / 2
        let cx = min(max(rect.midX + caretOffset, rect.minX + r + half), rect.maxX - r - half)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        if !pointsDown {
            p.addLine(to: CGPoint(x: cx - half, y: rect.minY))
            p.addLine(to: CGPoint(x: cx, y: rect.minY - caretHeight))
            p.addLine(to: CGPoint(x: cx + half, y: rect.minY))
        }
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY + r), radius: r)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX - r, y: rect.maxY), radius: r)
        if pointsDown {
            p.addLine(to: CGPoint(x: cx + half, y: rect.maxY))
            p.addLine(to: CGPoint(x: cx, y: rect.maxY + caretHeight))
            p.addLine(to: CGPoint(x: cx - half, y: rect.maxY))
        }
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY - r), radius: r)
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX + r, y: rect.minY), radius: r)
        p.closeSubpath()
        return p
    }
}

struct FloatingFormatBar: View {
    let store: EditorDocumentStore
    let surface: EditorSurface
    var compact = false
    let pointer: FloatingBarPointer

    /// Pill height (the caret and shadow live in the transparent inset around it).
    static let pillHeight: CGFloat = 30
    /// Transparent margin around the pill inside the hosting view: room for the caret and the shadow.
    static let inset: CGFloat = 18

    private var w: CGFloat { compact ? 23 : 26 }
    private let buttonHeight: CGFloat = 24

    var body: some View {
        let state = store.formattingState
        HStack(spacing: compact ? 1 : 2) {
            ForEach(InlineStyle.allCases, id: \.self) { style in
                FormatButton(help: shortcutHelp(styleTitle(style), inlineShortcutIDs[style] ?? ""), isActive: state.inline.contains(style), width: w, height: buttonHeight) {
                    store.activeSurface = surface
                    store.perform(.inline(style))
                } label: { InlineStyleGlyph(style: style) }
            }
            divider
            FormatButton(help: shortcutHelp("リンク", "link"), isActive: state.link != nil, width: w, height: buttonHeight) {
                store.activeSurface = surface
                store.openLinkPopover()
            } label: { Image(systemName: "link").font(.system(size: 12, weight: .semibold)) }
            FormatButton(help: "見出し（H1 → H2 → H3 → なし）", isActive: state.headingLevel != nil, width: compact ? 26 : 30, height: buttonHeight) {
                store.activeSurface = surface
                store.perform(.cycleHeading)
            } label: {
                Text(state.headingLevel.map { "H\($0)" } ?? "H").font(.system(size: 12, weight: .bold))
            }
            FormatButton(help: shortcutHelp("ANSI カラー", "ansi"), isActive: state.inANSIBlock, width: w, height: buttonHeight) {
                store.activeSurface = surface
                store.openANSIPalette()
            } label: { ANSIGlyph() }
            divider
            FormatButton(help: "書式を解除", width: compact ? 30 : 34, height: buttonHeight) {
                store.activeSurface = surface
                store.perform(.clearFormatting, actionName: "書式を解除")
            } label: { Text("解除").font(.system(size: 11, weight: .semibold)) }
        }
        .padding(.horizontal, 4)
        .frame(height: Self.pillHeight)
        .background {
            let shape = PointerPillShape(caretOffset: pointer.offset, pointsDown: pointer.pointsDown)
            shape.fill(Color(hex: 0x23252A))
                .shadow(color: .black.opacity(0.55), radius: 12, y: 5)
                .overlay(shape.stroke(Color(hex: 0x4F535E), lineWidth: 1))
        }
        // The surface is always dark, so glyphs stay light in either appearance.
        .environment(\.colorScheme, .dark)
        .padding(Self.inset)
        .fixedSize()
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.14)).frame(width: 1, height: 16).padding(.horizontal, compact ? 2 : 3)
    }

    private func styleTitle(_ style: InlineStyle) -> String {
        switch style {
        case .bold: "太字"
        case .italic: "斜体"
        case .underline: "下線"
        case .strikethrough: "取り消し線"
        case .spoiler: "スポイラー"
        case .code: "インラインコード"
        }
    }
}

/// Small four-colour glyph for the ANSI palette button.
struct ANSIGlyph: View {
    var body: some View {
        ZStack {
            Text("色").font(.system(size: 12, weight: .bold))
                .foregroundStyle(
                    LinearGradient(colors: [Color(ANSIForeground.red.color), Color(ANSIForeground.yellow.color), Color(ANSIForeground.cyan.color), Color(ANSIForeground.pink.color)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )
        }
    }
}

/// The top formatting toolbar (full and compact variants).
struct FormattingToolbar: View {
    @Environment(EditorDocumentStore.self) private var store
    let surface: EditorSurface
    var compact = false

    private var linkBinding: Binding<Bool> {
        Binding(get: { store.showLinkPopover && store.activeSurface == surface }, set: { store.showLinkPopover = $0 })
    }

    private var timestampBinding: Binding<Bool> {
        Binding(get: { store.showTimestampPicker && store.activeSurface == surface }, set: { store.showTimestampPicker = $0 })
    }

    private var ansiBinding: Binding<Bool> {
        Binding(get: { store.showANSIPalette && store.activeSurface == surface }, set: { store.showANSIPalette = $0 })
    }

    var body: some View {
        let state = store.formattingState
        HStack(spacing: 2) {
            if !compact {
                FormatButton(help: shortcutHelp("サイドバー", "sidebar"), isActive: false) { store.toggleSidebar() } label: {
                    Image(systemName: "sidebar.left").font(.system(size: 13))
                }
                groupDivider
            }
            ForEach(InlineStyle.allCases, id: \.self) { style in
                FormatButton(help: shortcutHelp(title(style), inlineShortcutIDs[style] ?? ""), isActive: state.inline.contains(style)) {
                    run(.format(.inline(style)))
                } label: { InlineStyleGlyph(style: style) }
            }
            groupDivider
            lineButton(.heading1, "H1", "見出し 1", "h1", state)
            lineButton(.heading2, "H2", "見出し 2", "h2", state)
            lineButton(.heading3, "H3", "見出し 3", "h3", state)
            lineButton(.subtext, "-#", "サブテキスト", "subtext", state)
            if !compact {
                FormatButton(help: shortcutHelp("引用", "quote"), isActive: state.lines.contains(.quote)) { run(.format(.line(.quote))) } label: {
                    Image(systemName: "text.quote").font(.system(size: 12, weight: .semibold))
                }
                FormatButton(help: shortcutHelp("箇条書き", "bullet"), isActive: state.lines.contains(.bullet)) { run(.format(.line(.bullet))) } label: {
                    Image(systemName: "list.bullet").font(.system(size: 12, weight: .semibold))
                }
                FormatButton(help: "番号付きリスト", isActive: state.lines.contains(.numbered)) { run(.format(.line(.numbered))) } label: {
                    Image(systemName: "list.number").font(.system(size: 12, weight: .semibold))
                }
                FormatButton(help: shortcutHelp("コードブロック", "codeblock"), isActive: state.inCodeBlock && !state.inANSIBlock) { run(.format(.codeBlock)) } label: {
                    Image(systemName: "curlybraces").font(.system(size: 12, weight: .semibold))
                }
            }
            groupDivider
            FormatButton(help: shortcutHelp("リンク", "link"), isActive: state.link != nil) { run(.link) } label: {
                Image(systemName: "link").font(.system(size: 12, weight: .semibold))
            }
            .popover(isPresented: linkBinding, arrowEdge: .bottom) {
                LinkPopoverView().environment(store)
            }
            FormatButton(help: shortcutHelp("日時スタンプ", "timestamp"), isActive: store.showTimestampPicker && store.activeSurface == surface) { run(.timestamp) } label: {
                Image(systemName: "clock").font(.system(size: 12, weight: .semibold))
            }
            .popover(isPresented: timestampBinding, arrowEdge: .bottom) {
                TimestampPickerView().environment(store)
            }
            FormatButton(help: shortcutHelp("ANSI カラー", "ansi"), isActive: state.inANSIBlock) { run(.ansiPalette) } label: { ANSIGlyph() }
                .popover(isPresented: ansiBinding, arrowEdge: .bottom) {
                    ANSIPaletteView().environment(store)
                }
            FormatButton(help: "書式を解除", width: 34) {
                store.activeSurface = surface
                store.perform(.clearFormatting, actionName: "書式を解除")
            } label: { Text("解除").font(.system(size: 11, weight: .semibold)) }

            Spacer(minLength: 8)

            if !compact {
                FormatButton(help: shortcutHelp("ショートカット一覧", "cheatsheet"), isActive: store.showCheatsheet) { store.toggleCheatsheet() } label: {
                    Image(systemName: "keyboard").font(.system(size: 12))
                }
                SettingsButton()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
    }

    private var groupDivider: some View {
        Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1, height: 18).padding(.horizontal, 5)
    }

    private func run(_ action: AppAction) {
        store.activeSurface = surface
        action.perform(on: store)
    }

    private func lineButton(_ prefix: LinePrefix, _ label: String, _ title: String, _ id: String, _ state: FormattingState) -> some View {
        FormatButton(help: shortcutHelp(title, id), isActive: state.lines.contains(prefix), width: 30) {
            run(.format(.line(prefix)))
        } label: {
            Text(label).font(.system(size: 12, weight: .bold, design: .rounded))
        }
    }

    private func title(_ style: InlineStyle) -> String {
        switch style {
        case .bold: "太字"
        case .italic: "斜体"
        case .underline: "下線"
        case .strikethrough: "取り消し線"
        case .spoiler: "スポイラー"
        case .code: "インラインコード"
        }
    }
}

struct SettingsButton: View {
    @Environment(EditorDocumentStore.self) private var store

    private var binding: Binding<Bool> {
        Binding(get: { store.showSettings && store.activeSurface == .main }, set: { store.showSettings = $0 })
    }

    var body: some View {
        FormatButton(help: "設定", isActive: store.showSettings && store.activeSurface == .main) {
            store.activeSurface = .main
            store.showSettings.toggle()
        } label: {
            Image(systemName: "gearshape").font(.system(size: 12))
        }
        .popover(isPresented: binding, arrowEdge: .bottom) {
            SettingsPopoverView().environment(store)
        }
    }
}

struct SettingsPopoverView: View {
    @Environment(EditorDocumentStore.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 14) {
            Text("設定").font(.headline)
            PreviewProfileSection()
            Divider()
            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("グローバルホットキー ⌘⇧D")
                    Text("どのアプリからでもクイック作成パネルを開きます").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Toggle("グローバルホットキー ⌘⇧D", isOn: $store.hotkeyEnabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            Divider()
            HStack(spacing: 0) {
                Text("プレビュー")
                Spacer(minLength: 8)
                NeutralSegmentedControl(selection: $store.previewTheme,
                                        options: PreviewTheme.allCases.map { ($0, $0.label) },
                                        segmentWidth: 64, height: 24)
            }
            HStack(spacing: 0) {
                Text("文字数の上限")
                Spacer(minLength: 8)
                NeutralSegmentedControl(selection: $store.limit,
                                        options: [(MessageLimit.standard, "2,000"), (MessageLimit.nitro, "Nitro 4,000")],
                                        segmentWidth: 82, height: 24)
            }
            if store.isDemo {
                Label("デモモード：下書きやアイコン画像は保存しません", systemImage: "flask")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(18)
        .frame(width: 352)
    }
}

/// SwiftUI wrapper of the shared avatar drawing (custom image or preset colour + white bubble).
struct PreviewAvatarImage: View {
    let image: NSImage?
    let preset: AvatarPreset
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    let stops = preset.gradientStops
                    LinearGradient(colors: [Color(hex: stops.light), Color(hex: stops.dark)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "text.bubble.fill")
                        .font(.system(size: (size * 0.425).rounded(), weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// "プレビューのプロフィール": mini preview, name field, colour swatches and image actions.
struct PreviewProfileSection: View {
    @Environment(EditorDocumentStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    /// Enabled "リセット": light blurple on dark (≈7:1 on the popover), deep blurple on light.
    private var resetColor: Color { colorScheme == .dark ? Color(hex: 0x8EA1FF) : Color(hex: 0x4752C4) }
    @FocusState private var nameFocused: Bool

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("プレビューのプロフィール").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("リセット") { store.resetPreviewProfile() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(store.previewProfileIsDefault ? Color.secondary.opacity(0.6) : resetColor)
                    .disabled(store.previewProfileIsDefault)
                    .help("表示名「あなた」・ブラープルのアイコンに戻します")
            }
            miniPreview
            VStack(alignment: .leading, spacing: 4) {
                Text("表示名").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    TextField("あなた", text: $store.previewAuthorName)
                        .textFieldStyle(.roundedBorder)
                        .focused($nameFocused)
                        .onSubmit { store.previewAuthorName = PreviewProfile.normalizedName(store.previewAuthorName) }
                    Text("\(store.previewAuthorName.count)/\(PreviewProfile.maxNameLength)")
                        .font(.system(size: 10.5, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("アイコン").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(store.previewAvatarImage != nil ? "画像を表示中" : store.previewAvatarPreset.label)
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
                HStack(spacing: 0) {
                    ForEach(Array(AvatarPreset.allCases.enumerated()), id: \.element) { index, preset in
                        if index > 0 { Spacer(minLength: 4) }
                        swatch(preset)
                    }
                }
                HStack(spacing: 8) {
                    Button {
                        store.choosePreviewAvatar()
                    } label: {
                        Label(store.previewAvatarImage != nil ? "画像を変更…" : "画像を選択…", systemImage: "photo")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(SecondaryDialogButtonStyle())
                    if store.previewAvatarImage != nil {
                        Button("画像を外す") { store.clearPreviewAvatar() }
                            .buttonStyle(DestructiveGhostButtonStyle())
                    }
                    Spacer(minLength: 0)
                }
                Text(store.previewAvatarImage == nil
                     ? "画像がないときは選んだ色のアイコンを表示します"
                     : "画像を外すと選んだ色のアイコンに戻ります")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var miniPreview: some View {
        let palette = store.previewTheme.palette
        return HStack(alignment: .center, spacing: 12) {
            PreviewAvatarImage(image: store.previewAvatarImage, preset: store.previewAvatarPreset, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(store.previewDisplayName)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Color(nsColor: palette.color(palette.header)))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text("今日 21:00")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(nsColor: palette.color(palette.muted)))
                        .fixedSize()
                }
                Text("こんにちは！").font(.system(size: 13.5))
                    .foregroundStyle(Color(nsColor: palette.color(palette.text)))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: palette.color(palette.background))))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
        .environment(\.colorScheme, store.previewTheme == .dark ? .dark : .light)
    }

    private func swatch(_ preset: AvatarPreset) -> some View {
        let selected = store.previewAvatarPreset == preset
        // With a custom image the colour is only the fallback: no check mark, and a quieter ring.
        let imageActive = store.previewAvatarImage != nil
        let ring: Color = !selected ? .clear : (imageActive ? Color.primary.opacity(0.32) : Color.primary.opacity(0.75))
        return Button {
            store.previewAvatarPreset = preset
        } label: {
            ZStack {
                Circle().fill(Color(hex: preset.hex))
                Circle().strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
                if selected && !imageActive {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                }
            }
            .frame(width: 26, height: 26)
            .padding(3)
            .overlay(Circle().strokeBorder(ring, lineWidth: imageActive ? 1.5 : 2))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(imageActive ? "\(preset.label) \(preset.hexString)（画像を外したときの色）" : "\(preset.label) \(preset.hexString)")
        .accessibilityLabel(preset.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
