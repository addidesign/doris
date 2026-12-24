import AppKit
import Carbon
import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let store = Store()
    let state = AppState()

    private var window: NSWindow!
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private var quickNoteHotKey: HotKey?
    private lazy var quickNote = QuickNotePanelController(store: store)
    private lazy var miniIcon = MiniIconController(store: store,
                                                   onOpen: { [weak self] in self?.showWindow() },
                                                   menu: { [weak self] in self?.miniIconMenu() ?? NSMenu() })
    private var cancellables = Set<AnyCancellable>()
    /// True while the window is wider than the user made it, to fit the sidebar.
    private var widenedForSidebar = false

    static let hotKeyDescription = "⌃⌥T"
    static let quickNoteHotKeyDescription = "⌃⌥N"

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()
        buildWindow()
        buildStatusItem()

        hotKey = HotKey(id: 1, keyCode: kVK_ANSI_T, modifiers: controlKey | optionKey) { [weak self] in
            self?.toggleWindow()
        }
        quickNoteHotKey = HotKey(id: 2, keyCode: kVK_ANSI_N, modifiers: controlKey | optionKey) { [weak self] in
            self?.toggleQuickNote()
        }

        state.$alwaysOnTop
            .sink { [weak self] onTop in self?.window.level = onTop ? .floating : .normal }
            .store(in: &cancellables)

        // The theme sets light or dark for the whole app, whatever the system appearance.
        ThemeManager.shared.$palette
            .sink { [weak self] palette in
                NSApp.appearance = NSAppearance(named: palette.isDark ? .darkAqua : .aqua)
                self?.window.backgroundColor = Theme.nsHex(palette.chrome)
            }
            .store(in: &cancellables)

        state.$miniMode
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] mini in self?.setMiniMode(mini) }
            .store(in: &cancellables)

        state.$showSidebar
            .removeDuplicates()
            .sink { [weak self] show in self?.fitWindowToSidebar(show) }
            .store(in: &cancellables)

        state.$showDockIcon
            .removeDuplicates()
            .sink { [weak self] show in
                NSApp.setActivationPolicy(show ? .regular : .accessory)
                // Changing the policy can push the window back; bring it forward again.
                DispatchQueue.main.async { self?.showWindow() }
            }
            .store(in: &cancellables)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.saveNow()
    }

    // MARK: Window

    private func buildWindow() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Doris"
        // The title bar takes the header's colour, so the two read as one.
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.nsChrome
        window.minSize = NSSize(width: 300, height: 320)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = NSHostingView(
            rootView: ThemedRoot {
                ContentView()
                    .environmentObject(store)
                    .environmentObject(state)
            }
        )
        window.center()
        window.setFrameAutosaveName("DorisMainWindow")
        WindowDocker.shared.attach(to: window)
    }

    /// On a board there's no text field to type in, so macOS would put the cursor in the search box
    /// (making it glow). Clear it, unless a card is being edited or something is being searched for.
    func releaseSearchFocusOnBoard() {
        guard state.isBoard(state.filter), state.openNoteID == nil, state.editingTodoID == nil,
              state.search.isEmpty, let field = window.firstResponder as? NSTextView, field.isFieldEditor else { return }
        window.makeFirstResponder(nil)
    }

    /// Fields in the main window (to-dos, cards, titles, search) type into an editor that checks spelling.
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        guard sender == window, client is NSTextField else { return nil }
        return SpellingFieldEditor.shared
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard (notification.object as? NSWindow) == window else { return }
        DispatchQueue.main.async { self.releaseSearchFocusOnBoard() }
    }

    /// Closing the window only hides it; the app keeps running in the menu bar.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    /// Showing the sidebar in a narrow window widens it to the left, so the list stays where it was.
    private func fitWindowToSidebar(_ show: Bool) {
        let extra = state.sidebarWidth - SidebarRail.width
        var frame = window.frame
        if show, frame.width < 560 {
            frame.size.width += extra
            frame.origin.x -= extra
            if let screen = window.screen?.visibleFrame, frame.minX < screen.minX {
                frame.origin.x = screen.minX
            }
            widenedForSidebar = true
        } else if !show, widenedForSidebar, frame.width - extra >= window.minSize.width {
            frame.size.width -= extra
            frame.origin.x += extra
            widenedForSidebar = false
        } else {
            return
        }
        window.setFrame(frame, display: true, animate: window.isVisible)
    }

    @objc func showWindow() {
        // Anything that brings the window back (the icon, ⌃⌥T, the Dock, a menu) ends mini mode.
        if state.miniMode { state.miniMode = false }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Mini mode

    @objc func enterMiniMode() { state.miniMode = true }

    private func setMiniMode(_ mini: Bool) {
        if mini {
            let screen = window.screen
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.15
                window.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self, self.state.miniMode else { return }
                self.window.orderOut(nil)
                self.window.alphaValue = 1
            })
            miniIcon.show(on: screen)
        } else {
            miniIcon.hide()
            window.alphaValue = 1
            showWindow()
        }
    }

    private func miniIconMenu() -> NSMenu {
        let menu = NSMenu()
        for (title, action) in [("Open Doris", #selector(showWindow)),
                                ("Quick Note", #selector(toggleQuickNote))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Doris", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        return menu
    }

    @objc func toggleWindow() {
        if window.isVisible && window.isKeyWindow && NSApp.isActive {
            window.orderOut(nil)
        } else {
            showWindow()
            if state.openNoteID == nil { state.focusNewTodo += 1 }
        }
    }

    // MARK: Menu bar icon

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = Self.menuBarImage()
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    /// Rebuilt each time it opens so the checkmarks are current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu == statusItem.menu else { return }
        menu.removeAllItems()

        let show = NSMenuItem(title: "Show / Hide Doris  (\(Self.hotKeyDescription))", action: #selector(toggleWindow), keyEquivalent: "")
        show.target = self
        menu.addItem(show)
        let quick = NSMenuItem(title: "Quick Note  (\(Self.quickNoteHotKeyDescription))", action: #selector(toggleQuickNote), keyEquivalent: "")
        quick.target = self
        menu.addItem(quick)
        if !state.miniMode {
            let mini = NSMenuItem(title: "Shrink to Corner Icon", action: #selector(enterMiniMode), keyEquivalent: "")
            mini.target = self
            menu.addItem(mini)
        }
        menu.addItem(.separator())

        addToggle(to: menu, title: "Always on Top", on: state.alwaysOnTop, action: #selector(toggleAlwaysOnTop))
        addToggle(to: menu, title: "Show in Dock", on: state.showDockIcon, action: #selector(toggleDockIcon))
        addToggle(to: menu, title: "Launch at Login", on: SMAppService.mainApp.status == .enabled, action: #selector(toggleLaunchAtLogin))

        menu.addItem(.separator())
        for (title, action) in [("Settings…", #selector(showSettings)),
                                ("Themes…", #selector(showThemes)),
                                ("Restore from Backup…", #selector(restoreFromBackup)),
                                ("Open Backups Folder", #selector(openBackupsFolder))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Doris", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func addToggle(to menu: NSMenu, title: String, on: Bool, action: Selector) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
        menu.addItem(item)
    }

    /// The app icon's "D" with a checkmark, as a monochrome menu bar image.
    static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let radius: CGFloat = 6.5
            let letter = NSBezierPath()
            letter.move(to: NSPoint(x: 3, y: 2.5))
            letter.line(to: NSPoint(x: 3, y: 15.5))
            letter.line(to: NSPoint(x: 15 - radius, y: 15.5))
            letter.appendArc(withCenter: NSPoint(x: 15 - radius, y: 9), radius: radius,
                             startAngle: 90, endAngle: -90, clockwise: true)
            letter.close()
            letter.lineWidth = 1.9
            letter.lineJoinStyle = .round

            let check = NSBezierPath()
            check.move(to: NSPoint(x: 5.9, y: 9.3))
            check.line(to: NSPoint(x: 7.9, y: 7.2))
            check.line(to: NSPoint(x: 11.3, y: 11.2))
            check.lineWidth = 1.7
            check.lineCapStyle = .round
            check.lineJoinStyle = .round

            NSColor.black.setStroke()
            letter.stroke()
            check.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Doris"
        return image
    }

    @objc func toggleAlwaysOnTop() { state.alwaysOnTop.toggle() }
    @objc func toggleDockIcon() { state.showDockIcon.toggle() }

    @objc func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert(error: error)
            alert.informativeText = "Launch at Login works best when the app is in your Applications folder. (\(error.localizedDescription))"
            alert.runModal()
        }
    }

    // MARK: Main menu (also makes ⌘C / ⌘V / ⌘Z etc. work in text fields)

    @objc func newTodo() {
        showWindow()
        if state.filter == .bin { state.filter = .all }
        state.openNoteID = nil
        if state.kindFilter == .notes { state.kindFilter = .all }
        state.focusNewTodo += 1
    }

    @objc func newNote() {
        showWindow()
        if state.filter == .bin { state.filter = .all }
        store.createNote(in: state)
    }

    @objc func toggleQuickNote() { quickNote.toggle() }
    @objc func showThemes() { SettingsController.shared.show(tab: .appearance) }
    @objc func showSettings() { SettingsController.shared.show() }
    @objc func dockWindow(_ sender: NSMenuItem) {
        if let width = sender.representedObject as? DockWidth { WindowDocker.shared.toggle(width) }
    }

    // MARK: Backups

    @objc func openBackupsFolder() {
        try? FileManager.default.createDirectory(at: store.backupsURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(store.backupsURL)
    }

    /// Pick a backup, confirm, then replace everything with it. The current data is backed up first.
    @objc func restoreFromBackup() {
        showWindow()
        try? FileManager.default.createDirectory(at: store.backupsURL, withIntermediateDirectories: true)
        let panel = NSOpenPanel()
        panel.title = "Restore from Backup"
        panel.message = "Choose a backup. Daily backups are named by the date they were made."
        panel.prompt = "Restore"
        panel.directoryURL = store.backupsURL
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let confirm = NSAlert()
        confirm.messageText = "Replace everything with “\(url.lastPathComponent)”?"
        confirm.informativeText = "All your current to-dos, notes, folders and labels are replaced by the backup's. They're saved to the Backups folder first, so you can restore them again if you change your mind."
        confirm.addButton(withTitle: "Restore")
        confirm.addButton(withTitle: "Cancel")
        guard confirm.runModal() == .alertFirstButtonReturn else { return }

        do {
            try store.restore(from: url)
            // Nothing that was open may exist any more.
            state.focusMode = false
            state.openNoteID = nil
            state.editingTodoID = nil
            state.filter = .all
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't restore “\(url.lastPathComponent)”"
            alert.informativeText = "Nothing was changed. The file may not be a Doris backup. (\(error.localizedDescription))"
            alert.runModal()
        }
    }

    @objc func toggleFocusMode() {
        guard state.openNoteID != nil else { NSSound.beep(); return }
        state.focusMode.toggle()
    }

    @objc func showBin() { state.filter = .bin; state.openNoteID = nil; showWindow() }

    @objc func showEverything() { state.kindFilter = .all; showWindow() }
    @objc func showOnlyTodos() { state.kindFilter = .todos; showWindow() }
    @objc func showOnlyNotes() { state.kindFilter = .notes; showWindow() }
    @objc func toggleSidebar() { state.showSidebar.toggle() }
    @objc func showAsList() { state.setBoard(false, for: state.filter); showWindow() }
    @objc func showAsBoard() {
        if state.filter == .bin { state.filter = .all }
        state.setBoard(true, for: state.filter)
        showWindow()
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appMenu = submenu(in: mainMenu, title: "Doris")
        appMenu.addItem(withTitle: "About Doris", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(item("Settings…", #selector(showSettings), ","))
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Doris", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Doris", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileMenu = submenu(in: mainMenu, title: "File")
        fileMenu.addItem(item("New To-Do", #selector(newTodo), "n"))
        fileMenu.addItem(item("New Note", #selector(newNote), "n", [.command, .shift]))
        fileMenu.addItem(item("Quick Note", #selector(toggleQuickNote), "n", [.command, .option]))
        fileMenu.addItem(.separator())
        fileMenu.addItem(item("Restore from Backup…", #selector(restoreFromBackup), ""))
        fileMenu.addItem(item("Open Backups Folder", #selector(openBackupsFolder), ""))
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let editMenu = submenu(in: mainMenu, title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        let spellingItem = editMenu.addItem(withTitle: "Spelling and Grammar", action: nil, keyEquivalent: "")
        let spellingMenu = NSMenu(title: "Spelling and Grammar")
        spellingMenu.addItem(withTitle: "Show Spelling and Grammar",
                             action: #selector(NSText.showGuessPanel(_:)), keyEquivalent: ":")
        spellingMenu.addItem(withTitle: "Check Document Now",
                             action: #selector(NSText.checkSpelling(_:)), keyEquivalent: ";")
        spellingMenu.addItem(.separator())
        spellingMenu.addItem(withTitle: "Check Spelling While Typing",
                             action: #selector(NSTextView.toggleContinuousSpellChecking(_:)), keyEquivalent: "")
        spellingMenu.addItem(withTitle: "Check Grammar With Spelling",
                             action: #selector(NSTextView.toggleGrammarChecking(_:)), keyEquivalent: "")
        spellingMenu.addItem(withTitle: "Correct Spelling Automatically",
                             action: #selector(NSTextView.toggleAutomaticSpellingCorrection(_:)), keyEquivalent: "")
        spellingItem.submenu = spellingMenu

        // Formatting for the note editor. The actions go to whichever note has the cursor.
        let formatMenu = submenu(in: mainMenu, title: "Format")
        let formats: [(String, Selector, String, NSEvent.ModifierFlags)] = [
            ("Bold", #selector(NoteNSTextView.formatBold(_:)), "b", .command),
            ("Italic", #selector(NoteNSTextView.formatItalic(_:)), "i", .command),
            ("Highlight", #selector(NoteNSTextView.formatHighlight(_:)), "h", [.command, .shift]),
            ("Strikethrough", #selector(NoteNSTextView.formatStrikethrough(_:)), "x", [.command, .shift]),
            ("Code", #selector(NoteNSTextView.formatCode(_:)), "e", .command),
            ("Link…", #selector(NoteNSTextView.formatLink(_:)), "k", .command),
            ("Table…", #selector(NoteNSTextView.insertTable(_:)), "", .command),
        ]
        for (title, action, key, modifiers) in formats {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            formatMenu.addItem(item)   // no target: it goes to the note editor with the cursor
        }

        let viewMenu = submenu(in: mainMenu, title: "View")
        viewMenu.addItem(item("Show To-Dos and Notes", #selector(showEverything), "1"))
        viewMenu.addItem(item("Show Only To-Dos", #selector(showOnlyTodos), "2"))
        viewMenu.addItem(item("Show Only Notes", #selector(showOnlyNotes), "3"))
        viewMenu.addItem(.separator())
        viewMenu.addItem(item("Show as List", #selector(showAsList), "1", [.command, .option]))
        viewMenu.addItem(item("Show as Board", #selector(showAsBoard), "2", [.command, .option]))
        viewMenu.addItem(.separator())
        viewMenu.addItem(item("Collapse / Expand Sidebar", #selector(toggleSidebar), "s", [.command, .control]))
        viewMenu.addItem(item("Focus on Note", #selector(toggleFocusMode), "f", [.command, .shift]))
        viewMenu.addItem(item("Bin", #selector(showBin), "b", [.command, .shift]))
        viewMenu.addItem(item("Toggle Always on Top", #selector(toggleAlwaysOnTop), "t", [.command, .shift]))
        viewMenu.addItem(item("Shrink to Corner Icon", #selector(enterMiniMode), "m", [.command, .shift]))
        for width in DockWidth.allCases {
            let dock = item(width.menuTitle,
                            #selector(dockWindow(_:)), width.key, [.command, .option, .control])
            dock.representedObject = width
            viewMenu.addItem(dock)
        }
        viewMenu.addItem(.separator())
        viewMenu.addItem(item("Themes…", #selector(showThemes), "t", [.command, .option]))

        let windowMenu = submenu(in: mainMenu, title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    private func submenu(in menu: NSMenu, title: String) -> NSMenu {
        let holder = NSMenuItem()
        menu.addItem(holder)
        let sub = NSMenu(title: title)
        holder.submenu = sub
        return sub
    }

    private func item(_ title: String, _ action: Selector, _ key: String,
                      _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = self
        return item
    }
}
