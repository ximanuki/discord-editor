import AppKit
import DiscordEditorCore
import SwiftUI

/// Masked-link popover with clipboard URL prefill.
struct LinkPopoverView: View {
    @Environment(EditorDocumentStore.self) private var store
    @FocusState private var focusedField: Field?

    enum Field { case label, url }

    var body: some View {
        @Bindable var store = store
        let valid = LinkFormatter.isWebURL(store.linkURL)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "link").foregroundStyle(Color.blurple)
                Text(store.linkIsEditingExisting ? "リンクを編集" : "リンクを挿入").font(.headline)
                Spacer()
                Text("⌘K").font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("表示テキスト").font(.caption).foregroundStyle(.secondary)
                TextField("例：公式サイト", text: $store.linkLabel)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .label)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("URL").font(.caption).foregroundStyle(.secondary)
                    if store.linkPrefilledFromClipboard {
                        Label("クリップボードから", systemImage: "doc.on.clipboard")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(Color.blurple.opacity(0.18)))
                            .foregroundStyle(Color.blurple)
                    }
                }
                TextField("https://", text: $store.linkURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .focused($focusedField, equals: .url)
                    .onSubmit { store.applyLink() }
                if !valid && store.linkURL.count > 8 {
                    Text("http:// または https:// で始まる URL を入力してください").font(.caption2).foregroundStyle(.red)
                }
            }
            Text(previewMarkdown).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            HStack {
                if store.linkIsEditingExisting {
                    Button("リンク解除") { store.removeLink() }
                        .buttonStyle(DestructiveGhostButtonStyle())
                }
                Spacer()
                Button("キャンセル") { store.showLinkPopover = false }
                    .keyboardShortcut(.cancelAction)
                Button(store.linkIsEditingExisting ? "更新" : "挿入") { store.applyLink() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(BlurpleButtonStyle())
                    .disabled(!valid)
            }
        }
        .padding(16)
        .frame(width: 340)
        .onAppear { focusedField = store.linkLabel.isEmpty ? .label : .url }
    }

    private var previewMarkdown: String {
        let label = store.linkLabel.isEmpty ? store.linkURL : store.linkLabel
        return "[\(label)](\(store.linkURL))"
    }
}

/// Discord ANSI colour palette with live swatch preview.
struct ANSIPaletteView: View {
    @Environment(EditorDocumentStore.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ANSI カラー").font(.headline)
                Text("```ansi").font(.caption.monospaced()).foregroundStyle(.secondary)
                Spacer()
                Text("⌘⇧A").font(.caption.monospaced()).foregroundStyle(.secondary)
            }

            section("文字色") {
                swatchGrid(
                    items: ANSIForeground.allCases.map { ($0.code, Color($0.color), $0.japaneseName, $0.name) },
                    selected: store.ansiDraft.foreground?.code
                ) { code in
                    store.ansiDraft.foreground = store.ansiDraft.foreground?.code == code ? nil : ANSIForeground(rawValue: code)
                }
            }

            section("背景色") {
                swatchGrid(
                    items: ANSIBackground.allCases.map { ($0.code, Color($0.color), $0.japaneseName, $0.name) },
                    selected: store.ansiDraft.background?.code
                ) { code in
                    store.ansiDraft.background = store.ansiDraft.background?.code == code ? nil : ANSIBackground(rawValue: code)
                }
            }

            HStack(spacing: 8) {
                chip("太字", systemImage: "bold", isOn: store.ansiDraft.bold) { store.ansiDraft.bold.toggle() }
                chip("下線", systemImage: "underline", isOn: store.ansiDraft.underline) { store.ansiDraft.underline.toggle() }
                Spacer()
                Button {
                    store.ansiDraft = .plain
                } label: {
                    Label("クリア", systemImage: "xmark.circle").font(.caption)
                }
                .buttonStyle(.borderless)
            }

            // Live swatch preview in a Discord-style code block.
            VStack(alignment: .leading, spacing: 6) {
                ansiSample
                Text(store.ansiDraft.escapeSequence.replacingOccurrences(of: "\u{1B}", with: "␛"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color(hex: 0x949BA4))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x2B2D31)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: 0x1E1F22), lineWidth: 1))

            HStack {
                Button("リセット") { store.resetANSI() }
                    .help("選択範囲の色指定を外す（ブロック内ではカーソル位置に ␛[0m を挿入）")
                Spacer()
                Button("キャンセル") { store.showANSIPalette = false }
                    .keyboardShortcut(.cancelAction)
                Button("適用") { store.applyANSI() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(BlurpleButtonStyle())
            }
        }
        .padding(16)
        .frame(width: 360)
    }

    private var ansiSample: some View {
        let style = store.ansiDraft
        var text = Text("サンプル Sample 123")
            .font(.system(size: 13, weight: style.bold ? .bold : .regular, design: .monospaced))
            .foregroundColor(style.foreground.map { Color($0.color) } ?? Color(hex: 0xDBDEE1))
        if style.underline { text = text.underline() }
        return text
            .padding(.horizontal, 2)
            .background(style.background.map { Color($0.color) } ?? Color.clear)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    private func swatchGrid(items: [(Int, Color, String, String)], selected: Int?, onTap: @escaping (Int) -> Void) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(38), spacing: 4), count: 8), spacing: 4) {
            ForEach(items, id: \.0) { item in
                Button { onTap(item.0) } label: {
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(item.1)
                            .frame(width: 26, height: 26)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(selected == item.0 ? Color.white : Color.primary.opacity(0.18), lineWidth: selected == item.0 ? 2 : 0.5)
                            )
                            .overlay {
                                if selected == item.0 {
                                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(item.0 == 37 || item.0 == 47 ? Color.black : Color.white)
                                }
                            }
                            .shadow(color: selected == item.0 ? Color.blurple.opacity(0.6) : .clear, radius: 3)
                        Text(item.2).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(width: 38)
                }
                .buttonStyle(.plain)
                .help("\(item.3)（\(item.0)）")
            }
        }
    }

    private func chip(_ title: String, systemImage: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(isOn ? Color.blurple : Color.primary.opacity(0.08)))
                .foregroundStyle(isOn ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

/// ⌘/ keyboard shortcut cheatsheet overlay.
struct CheatsheetView: View {
    @Environment(EditorDocumentStore.self) private var store

    var body: some View {
        let groups = ["インライン", "行", "色", "全体"]
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { store.toggleCheatsheet() }
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: "keyboard").foregroundStyle(Color.blurple)
                    Text("キーボードショートカット").font(.title3.weight(.semibold))
                    Spacer()
                    Button { store.toggleCheatsheet() } label: { Image(systemName: "xmark.circle.fill").font(.title3) }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 28) {
                    ForEach([[groups[0], groups[2]], [groups[1], groups[3]]], id: \.self) { column in
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(column, id: \.self) { group in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(group).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    ForEach(Shortcuts.all.filter { $0.group == group }) { spec in
                                        row(spec.title, spec.display)
                                    }
                                    if group == "全体" {
                                        row("クイック作成パネル（どこからでも）", "⌘⇧D")
                                    }
                                }
                            }
                        }
                        .frame(width: 270, alignment: .leading)
                    }
                }
                Text("選択範囲にもう一度同じ操作をすると書式が外れます（入れ子の書式は保持）。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(22)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
            .shadow(color: .black.opacity(0.3), radius: 24, y: 10)
        }
    }

    private func row(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title).font(.callout)
            Spacer()
            Text(keys)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
        }
    }
}

/// Non-blocking toast (`コピーしました · N 文字`).
struct ToastView: View {
    let message: ToastMessage

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(hex: 0x23A559))
            Text(message.text).font(.callout.weight(.medium))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Capsule().fill(.thickMaterial))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Discord timestamp picker (`日時スタンプ生成`, ⌘⇧T).
struct TimestampPickerView: View {
    @Environment(EditorDocumentStore.self) private var store

    var body: some View {
        @Bindable var store = store
        let unix = Int64(store.timestampDate.timeIntervalSince1970.rounded(.down))
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "clock").foregroundStyle(Color.blurple)
                Text("日時スタンプ").font(.headline)
                Spacer()
                Text("⌘⇧T").font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                DiscordDateTimeField(date: $store.timestampDate)
                Spacer()
            }
            HStack(spacing: 6) {
                ForEach(TimestampPreset.allCases) { preset in
                    Button(preset.label) { store.timestampDate = preset.date(from: store.now()) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            VStack(spacing: 2) {
                ForEach(TimestampStyle.pickerOrder, id: \.self) { style in
                    let selected = store.timestampStyle == style
                    Button { store.timestampStyle = style } label: {
                        HStack(spacing: 8) {
                            Text(style.rawValue)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .frame(width: 18, height: 18)
                                .background(RoundedRectangle(cornerRadius: 4).fill(selected ? Color.white.opacity(0.25) : Color.primary.opacity(0.08)))
                            Text(style.japaneseLabel).font(.system(size: 12)).frame(width: 96, alignment: .leading)
                            Spacer(minLength: 4)
                            Text(DiscordTimestampFormatter.format(unix: unix, style: style, now: store.now()))
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xFFFFFF, opacity: selected ? 0.2 : 0.08)))
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(selected ? Color.blurple : Color.clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(TimestampTag.make(unix: unix, style: store.timestampStyle))
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                .textSelection(.enabled)
            HStack {
                Spacer()
                Button("キャンセル") { store.showTimestampPicker = false }
                    .keyboardShortcut(.cancelAction)
                Button("挿入") { store.insertTimestamp() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(BlurpleButtonStyle())
            }
        }
        .padding(16)
        .frame(width: 380)
    }
}

/// Discord-styled `yyyy-MM-dd HH:mm` field. Click a segment, then type digits or use ↑/↓ (←/→/Tab move).
/// Replaces NSDatePicker, whose focused segment is always drawn in the system accent blue.
struct DiscordDateTimeField: View {
    @Binding var date: Date

    enum Segment: Int, CaseIterable {
        case year, month, day, hour, minute

        var component: Calendar.Component {
            switch self {
            case .year: .year
            case .month: .month
            case .day: .day
            case .hour: .hour
            case .minute: .minute
            }
        }

        var digits: Int { self == .year ? 4 : 2 }

        var label: String {
            switch self {
            case .year: "年"
            case .month: "月"
            case .day: "日"
            case .hour: "時"
            case .minute: "分"
            }
        }
    }

    @State private var selected: Segment?
    @State private var typed = ""
    @FocusState private var focused: Bool

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    var body: some View {
        HStack(spacing: 0) {
            segment(.year)
            separator("-")
            segment(.month)
            separator("-")
            segment(.day)
            separator(" ")
            segment(.hour)
            separator(":")
            segment(.minute)
        }
        .font(.system(size: 13, weight: .medium).monospacedDigit())
        .padding(.horizontal, 6)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(hex: 0x1E1F22)))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(focused ? Color.blurple.opacity(0.9) : Color.white.opacity(0.08), lineWidth: 1)
        )
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onChange(of: focused) { _, isFocused in
            if !isFocused { selected = nil; typed = "" } else if selected == nil { selected = .year }
        }
        .onKeyPress(.upArrow) { step(1); return .handled }
        .onKeyPress(.downArrow) { step(-1); return .handled }
        .onKeyPress(.leftArrow) { move(-1); return .handled }
        .onKeyPress(.rightArrow) { move(1); return .handled }
        .onKeyPress(.tab) { move(1) ? .handled : .ignored }
        .onKeyPress(characters: .decimalDigits, phases: .down) { press in
            type(press.characters); return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("日時")
        .accessibilityValue(Self.formatter.string(from: date))
        .accessibilityAdjustableAction { direction in
            step(direction == .increment ? 1 : -1)
        }
    }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private func value(_ segment: Segment) -> Int { calendar.component(segment.component, from: date) }

    private func segment(_ segment: Segment) -> some View {
        let isSelected = focused && selected == segment
        let text = isSelected && !typed.isEmpty ? typed : String(format: "%0\(segment.digits)d", value(segment))
        return Text(text)
            .foregroundStyle(Color.white.opacity(isSelected ? 1 : 0.92))
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isSelected ? Color.blurple : Color.clear)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                selected = segment
                typed = ""
                focused = true
            }
            .help(segment.label)
    }

    private func separator(_ text: String) -> some View {
        Text(text).foregroundStyle(Color.white.opacity(0.55))
    }

    private func step(_ delta: Int) {
        guard let segment = selected ?? (focused ? .year : nil) else { return }
        typed = ""
        if let next = calendar.date(byAdding: segment.component, value: delta, to: date) { date = next }
    }

    @discardableResult
    private func move(_ delta: Int) -> Bool {
        typed = ""
        let current = selected?.rawValue ?? -1
        guard let next = Segment(rawValue: current + delta) else { return false }
        selected = next
        return true
    }

    private func type(_ characters: String) {
        guard let segment = selected else { return }
        typed += characters
        guard typed.count >= segment.digits else { return }
        let number = Int(typed.suffix(segment.digits)) ?? 0
        typed = ""
        set(segment, to: number)
        move(1)
    }

    private func set(_ segment: Segment, to number: Int) {
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        switch segment {
        case .year: parts.year = max(1970, min(9999, number))
        case .month: parts.month = max(1, min(12, number))
        case .day: parts.day = max(1, number)
        case .hour: parts.hour = min(23, number)
        case .minute: parts.minute = min(59, number)
        }
        // Clamp the day to the length of the (possibly changed) month.
        if let monthStart = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: 1)),
           let days = calendar.range(of: .day, in: .month, for: monthStart) {
            parts.day = min(parts.day ?? 1, days.count)
        }
        if let next = calendar.date(from: parts) { date = next }
    }
}
