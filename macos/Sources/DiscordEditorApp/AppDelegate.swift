import AppKit
import DiscordEditorCore
import SwiftUI

/// Command-line flags.
struct LaunchOptions {
    var demo = false
    var showWindow = false
    var showQuickPanel = false
    var showANSIPalette = false
    var showTimestampPicker = false
    var showDeleteConfirm = false
    var showSettings = false
    /// Demo-only: image applied as the preview avatar (in memory) for verification shots.
    var previewAvatarPath: URL?
    var verifySnapshotDir: URL?
    var renderIcon: (url: URL, size: Int)?

    static func parse(_ arguments: [String]) -> LaunchOptions {
        var options = LaunchOptions()
        var index = 1
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--demo": options.demo = true
            case "--show-window": options.showWindow = true
            case "--show-quick-panel": options.showQuickPanel = true
            case "--show-ansi-palette": options.showANSIPalette = true
            case "--show-timestamp-picker": options.showTimestampPicker = true
            case "--show-delete-confirm": options.showDeleteConfirm = true
            case "--show-settings": options.showSettings = true
            case "--preview-avatar":
                if index + 1 < arguments.count {
                    options.previewAvatarPath = URL(fileURLWithPath: arguments[index + 1])
                    index += 1
                }
            case "--verify-snapshot-dir":
                if index + 1 < arguments.count {
                    options.verifySnapshotDir = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
                    options.showWindow = true
                    index += 1
                }
            case "--render-icon":
                if index + 2 < arguments.count, let size = Int(arguments[index + 2]) {
                    options.renderIcon = (URL(fileURLWithPath: arguments[index + 1]), size)
                    index += 2
                }
            default: break
            }
            index += 1
        }
        return options
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    let options: LaunchOptions
    let store: EditorDocumentStore
    private var mainWindow: NSWindow?
    private var quickPanel: NSPanel?
    private var statusItem: NSStatusItem?
    private var keyMonitor: Any?

    init(options: LaunchOptions) {
        self.options = options
        if options.demo {
            store = EditorDocumentStore(demo: ())
        } else {
            store = EditorDocumentStore(libraryStore: LibraryStore(fileURL: LibraryStore.defaultURL()))
        }
        super.init()
    }

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        store.openMainWindow = { [weak self] in self?.showMainWindow() }
        store.openQuickPanel = { [weak self] in self?.showQuickPanel() }
        NSApp.applicationIconImage = IconRenderer.image(size: 512)
        buildMainMenu()
        setUpStatusItem()
        setUpKeyMonitor()
        setUpHotKey()

        showMainWindow()
        if options.showQuickPanel { showQuickPanel() }

        if options.demo {
            // Focus the editor and restore the demo selection once layout has settled.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                MainActor.assumeIsolated { self?.prepareDemoSelection() }
            }
        }
        if let dir = options.verifySnapshotDir {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                MainActor.assumeIsolated { self?.writeVerificationArtifacts(to: dir) }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showMainWindow() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.flushSave()
        store.stopWatchingLibrary()
    }

    func windowWillClose(_ notification: Notification) {
        store.flushSave()
    }

    // MARK: Windows

    func showMainWindow() {
        if mainWindow == nil {
            let hosting = NSHostingController(rootView: MainEditorView().environment(store))
            hosting.sizingOptions = []
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1120, height: 720),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.contentViewController = hosting
            window.setContentSize(NSSize(width: 1120, height: 720))
            window.minSize = NSSize(width: 880, height: 560)
            window.title = store.isDemo ? "Discord Editor（デモ）" : "Discord Editor"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.tabbingMode = .disallowed
            window.setFrameAutosaveName(store.isDemo ? "" : "MainWindow")
            if store.isDemo || !window.setFrameUsingName("MainWindow") {
                window.center()
            }
            mainWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
        store.activeSurface = .main
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.store.editor(for: .main)?.focus() }
        }
    }

    func showQuickPanel() {
        if quickPanel == nil {
            let hosting = NSHostingController(rootView: QuickComposeView().environment(store))
            hosting.sizingOptions = []
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 700, height: 600),
                styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panel.contentViewController = hosting
            panel.setContentSize(NSSize(width: 700, height: 600))
            panel.minSize = NSSize(width: 600, height: 400)
            panel.title = "クイック作成"
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = true
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.becomesKeyOnlyIfNeeded = false
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            panel.delegate = self
            quickPanel = panel
        }
        guard let panel = quickPanel else { return }
        positionQuickPanel(panel)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        store.activeSurface = .quick
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.store.editor(for: .quick)?.focus() }
        }
    }

    func toggleQuickPanel() {
        if let panel = quickPanel, panel.isVisible, panel.isKeyWindow {
            panel.orderOut(nil)
            store.flushSave()
        } else {
            showQuickPanel()
        }
    }

    private func positionQuickPanel(_ panel: NSPanel) {
        if let button = statusItem?.button, let buttonWindow = button.window, buttonWindow.frame.width > 0,
           let screen = buttonWindow.screen ?? NSScreen.main {
            let anchor = buttonWindow.frame
            var x = anchor.midX - panel.frame.width / 2
            x = min(max(screen.visibleFrame.minX + 8, x), screen.visibleFrame.maxX - panel.frame.width - 8)
            let y = screen.visibleFrame.maxY - panel.frame.height - 6
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        } else if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.maxY - panel.frame.height - 40))
        }
    }

    // MARK: Status item

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Discord Editor")
            image?.isTemplate = true
            button.image = image
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Discord Editor — クイック作成（⌘⇧D）"
        }
        statusItem = item
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            menu.addItem(withTitle: "クイック作成を開く", action: #selector(menuShowQuickPanel), keyEquivalent: "").target = self
            menu.addItem(withTitle: "通常ウィンドウを開く", action: #selector(menuShowMainWindow), keyEquivalent: "").target = self
            menu.addItem(.separator())
            let hotkey = menu.addItem(withTitle: "グローバルホットキー ⌘⇧D", action: #selector(menuToggleHotkey), keyEquivalent: "")
            hotkey.target = self
            hotkey.state = store.hotkeyEnabled ? .on : .off
            menu.addItem(.separator())
            menu.addItem(withTitle: "Discord Editor を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            statusItem?.menu = menu
            statusItem?.button?.performClick(nil)
            statusItem?.menu = nil
        } else {
            toggleQuickPanel()
        }
    }

    @objc private func menuShowQuickPanel() { showQuickPanel() }
    @objc private func menuShowMainWindow() { showMainWindow() }
    @objc private func menuToggleHotkey() { store.hotkeyEnabled.toggle() }

    // MARK: Hot key

    private func setUpHotKey() {
        HotKeyCenter.shared.onPress = { [weak self] in self?.toggleQuickPanel() }
        store.onHotkeyPreferenceChanged = { [weak self] enabled in
            // Demo launches stay isolated: never grab the user's global shortcut.
            if enabled && !(self?.store.isDemo ?? true) {
                HotKeyCenter.shared.register()
            } else {
                HotKeyCenter.shared.unregister()
            }
        }
        // Demo launches stay isolated and never grab the user's global shortcut.
        if store.hotkeyEnabled && !store.isDemo {
            HotKeyCenter.shared.register()
        }
    }

    // MARK: Keyboard shortcuts

    private func setUpKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            nonisolated(unsafe) let event = event
            let consumed = MainActor.assumeIsolated { self?.handleKeyDown(event) ?? false }
            return consumed ? nil : event
        }
    }

    /// Returns true when the event was consumed.
    private func handleKeyDown(_ event: NSEvent) -> Bool {
        guard let key = NSApp.keyWindow, key === mainWindow || key === quickPanel else { return false }
        if event.keyCode == UInt16(53) { // Esc closes overlays
            if store.showCheatsheet { store.toggleCheatsheet(); return true }
            if key === quickPanel, !store.isComposing { quickPanel?.orderOut(nil); return true }
            return false
        }
        guard let spec = Shortcuts.match(event) else { return false }
        // Never steal keys from the IME while it is composing (e.g. Japanese 変換中).
        if store.isComposing { return false }
        // Typing ⌘B etc. in the sidebar search / rename fields must not edit the draft.
        if spec.action.editsDocument, !(key.firstResponder is DiscordTextView) { return false }
        store.activeSurface = key === quickPanel ? .quick : .main
        spec.action.perform(on: store)
        return true
    }

    // MARK: Menu

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Discord Editor について", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "クイック作成パネル", action: #selector(menuShowQuickPanel), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Discord Editor を隠す", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "ほかを隠す", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Discord Editor を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "編集")
        editMenu.addItem(withTitle: "取り消す", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "やり直す", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "カット", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "コピー", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "ペースト", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "すべてを選択", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        let find = editMenu.addItem(withTitle: "検索…", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f")
        find.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let formatItem = NSMenuItem()
        let formatMenu = NSMenu(title: "書式")
        var lastGroup = ""
        for (index, spec) in Shortcuts.all.enumerated() where spec.group != "全体" {
            if !lastGroup.isEmpty && spec.group != lastGroup { formatMenu.addItem(.separator()) }
            lastGroup = spec.group
            formatMenu.addItem(menuItem(for: spec, index: index))
        }
        formatMenu.addItem(.separator())
        let numbered = formatMenu.addItem(withTitle: "番号付きリスト", action: #selector(menuNumbered), keyEquivalent: "")
        numbered.target = self
        let clear = formatMenu.addItem(withTitle: "書式を解除", action: #selector(menuClear), keyEquivalent: "")
        clear.target = self
        formatItem.submenu = formatMenu
        mainMenu.addItem(formatItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "表示")
        for (index, spec) in Shortcuts.all.enumerated() where spec.group == "全体" {
            viewMenu.addItem(menuItem(for: spec, index: index))
        }
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "プレビュー：Dark / Light 切替", action: #selector(menuTogglePreviewTheme), keyEquivalent: "").target = self
        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "ウインドウ")
        windowMenu.addItem(withTitle: "通常ウィンドウ", action: #selector(menuShowMainWindow), keyEquivalent: "").target = self
        windowMenu.addItem(withTitle: "しまう", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "閉じる", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    private func menuItem(for spec: ShortcutSpec, index: Int) -> NSMenuItem {
        let item = NSMenuItem(title: spec.title, action: #selector(menuShortcut(_:)), keyEquivalent: spec.key == "." ? ">" : spec.key)
        item.keyEquivalentModifierMask = spec.key == "." ? [.command] : spec.modifiers
        item.tag = index
        item.target = self
        return item
    }

    /// Disables draft-editing menu items (and so their key equivalents) while a plain text field has focus.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard menuItem.action == #selector(menuShortcut(_:)) || menuItem.action == #selector(menuNumbered)
                || menuItem.action == #selector(menuClear) else { return true }
        if menuItem.action == #selector(menuShortcut(_:)) {
            guard Shortcuts.all.indices.contains(menuItem.tag), Shortcuts.all[menuItem.tag].action.editsDocument else { return true }
        }
        return !Self.plainTextFieldHasFocus
    }

    /// True when keyboard focus is in a text input that is not a Markdown editor (search, rename, popover fields).
    private static var plainTextFieldHasFocus: Bool {
        guard let responder = NSApp.keyWindow?.firstResponder else { return false }
        return responder is NSText && !(responder is DiscordTextView)
    }

    @objc private func menuShortcut(_ sender: NSMenuItem) {
        guard Shortcuts.all.indices.contains(sender.tag) else { return }
        Shortcuts.all[sender.tag].action.perform(on: store)
    }

    @objc private func menuNumbered() { store.perform(.line(.numbered)) }
    @objc private func menuClear() { store.perform(.clearFormatting, actionName: "書式を解除") }
    @objc private func menuTogglePreviewTheme() { store.previewTheme = store.previewTheme == .dark ? .light : .dark }

    // MARK: Demo & verification

    private func prepareDemoSelection() {
        guard let window = mainWindow else { return }
        NSApp.activate(ignoringOtherApps: true)
        if !options.showQuickPanel { window.makeKeyAndOrderFront(nil) }
        store.activeSurface = .main
        if let editor = store.editor(for: .main) {
            editor.focus()
            editor.apply(TextEdit(text: store.text, selection: DemoContent.selection), actionName: "選択")
        }
        if options.showTimestampPicker {
            store.activeSurface = options.showQuickPanel ? .quick : .main
            store.openTimestampPicker()
        } else if options.showANSIPalette {
            store.activeSurface = options.showQuickPanel ? .quick : .main
            store.openANSIPalette()
        }
        if options.showDeleteConfirm {
            store.pendingDeleteItem = store.activeItem
        }
        if options.showSettings {
            // Show a customised profile so the shot exercises the name / colour wiring.
            store.previewAuthorName = "Alex"
            store.previewAvatarPreset = .green
            if let path = options.previewAvatarPath { store.setPreviewAvatar(from: path) }
            store.activeSurface = .main
            store.openProfileSettings()
        }
    }

    private func writeVerificationArtifacts(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var windows: [String: Int] = [:]
        if let mainWindow { windows["main"] = mainWindow.windowNumber }
        if let quickPanel, quickPanel.isVisible { windows["quick"] = quickPanel.windowNumber }
        for window in NSApp.windows where window.isVisible && String(describing: type(of: window)).contains("Popover") {
            windows["popover"] = window.windowNumber
            if let content = window.contentView {
                snapshotView(content, to: directory.appendingPathComponent("inapp-popover.png"), opaqueBackground: true)
                if options.showSettings {
                    snapshotView(content, to: directory.appendingPathComponent("settings-profile-popover.png"), opaqueBackground: true)
                }
            }
        }
        windows["pid"] = Int(ProcessInfo.processInfo.processIdentifier)
        if let data = try? JSONSerialization.data(withJSONObject: windows, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent("windows.json"))
        }
        // In-process fallback renders (used only if `screencapture` is unavailable).
        if let mainWindow { snapshot(mainWindow, to: directory.appendingPathComponent("inapp-main-window.png")) }
        if let quickPanel, quickPanel.isVisible { snapshot(quickPanel, to: directory.appendingPathComponent("inapp-quick-panel.png")) }
        if let mainWindow, let sheet = mainWindow.attachedSheet {
            windows["sheet"] = sheet.windowNumber
            snapshot(sheet, to: directory.appendingPathComponent("inapp-delete-confirm.png"))
            snapshotWindow(mainWindow, withSheet: sheet, to: directory.appendingPathComponent("delete-confirm-sheet.png"))
        }
        FileHandle.standardOutput.write(Data("VERIFY_READY \(windows)\n".utf8))
    }

    /// Composites an attached sheet over its parent window (in-process; sheets are separate windows,
    /// so `cacheDisplay` on the parent alone would miss them). The parent is dimmed like the system does.
    private func snapshotWindow(_ parent: NSWindow, withSheet sheet: NSWindow, to url: URL) {
        guard let parentView = parent.contentView?.superview ?? parent.contentView,
              let sheetView = sheet.contentView?.superview ?? sheet.contentView,
              let parentRep = parentView.bitmapImageRepForCachingDisplay(in: parentView.bounds),
              let sheetRep = sheetView.bitmapImageRepForCachingDisplay(in: sheetView.bounds) else { return }
        parentView.cacheDisplay(in: parentView.bounds, to: parentRep)
        sheetView.cacheDisplay(in: sheetView.bounds, to: sheetRep)
        guard let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: parentRep.pixelsWide, pixelsHigh: parentRep.pixelsHigh,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        out.size = parentRep.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
        let bounds = NSRect(origin: .zero, size: parentRep.size)
        parentRep.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: false, hints: nil)
        NSColor.black.withAlphaComponent(0.25).setFill()
        bounds.fill(using: .sourceOver)
        // Sheet position relative to the parent's frame (AppKit origin is bottom-left).
        let origin = NSPoint(x: sheet.frame.minX - parent.frame.minX, y: sheet.frame.minY - parent.frame.minY)
        let sheetRect = NSRect(origin: origin, size: sheetRep.size)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = 18
        shadow.shadowOffset = NSSize(width: 0, height: -6)
        shadow.set()
        sheet.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            NSBezierPath(roundedRect: sheetRect, xRadius: 12, yRadius: 12).fill()
        }
        NSShadow().set()
        NSBezierPath(roundedRect: sheetRect, xRadius: 12, yRadius: 12).addClip()
        sheetRep.draw(in: sheetRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        if let data = out.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
    }

    private func snapshot(_ window: NSWindow, to url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView else { return }
        snapshotView(view, to: url)
    }

    /// Renders a view in-process. Popover material is not captured by `cacheDisplay`, so popovers are
    /// composited over the resolved window background colour of their appearance.
    private func snapshotView(_ view: NSView, to url: URL, opaqueBackground: Bool = false) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        var output = rep
        if opaqueBackground,
           let flat = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: rep.pixelsWide, pixelsHigh: rep.pixelsHigh,
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            flat.size = rep.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: flat)
            let bounds = NSRect(origin: .zero, size: rep.size)
            view.effectiveAppearance.performAsCurrentDrawingAppearance {
                NSColor.windowBackgroundColor.setFill()
                NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
            }
            rep.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
            output = flat
        }
        if let data = output.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
    }
}
