import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var grids: [GridWindowController] = []
    private var picker: LayoutPickerController?
    private var pendingURLs: [URL] = []
    private var autosave: Timer?
    private var terminating = false
    private var launched = false
    private var pendingRequests: [RemoteRequest] = []
    private var broadcast: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.applyLook()
        NSApp.mainMenu = MainMenu.build()
        guard VLC.shared.instance != nil else {
            let alert = NSAlert()
            alert.messageText = "Couldn't start the VLC engine"
            alert.informativeText = "libVLC failed to initialise. Rebuild Video Grid with VLC.app installed in /Applications."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        StartFolder.reconnectIfNeeded()
        Speakers.startWatching()
        // Command line: VideoGrid --layout XOO/XOO [--play] file1 file2 …  skips the picker.
        let args = Array(CommandLine.arguments.dropFirst())
        if let i = args.firstIndex(of: "--layout"), i + 1 < args.count,
           let layout = try? GridLayout.parse(args[i + 1]) {
            let files = args.enumerated()
                .filter { $0.offset != i && $0.offset != i + 1 && !$0.element.hasPrefix("-") }
                .map { URL(fileURLWithPath: $0.element) }
            pendingURLs += files
            openGrid(layout)
            if args.contains("--play") { grids.last?.playPauseAll(nil) }
            #if VLCGRID_DEBUG
            if let dir = ProcessInfo.processInfo.environment["VLCGRID_TEST"], let g = grids.last {
                DebugHarness.run(g, outDir: dir)
            }
            #endif
        } else {
            switch Prefs.launch {
            case .resume: if !restoreSession() { openDefaultWindows() }
            case .defaults: openDefaultWindows()
            case .ask: showPicker()
            case .session:
                if !(Prefs.launchSession.map { openSession(named: $0, replacing: false) } ?? false) { openDefaultWindows() }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        #if VLCGRID_DEBUG
        if let dir = ProcessInfo.processInfo.environment["VLCGRID_FEATURES"] { DebugHarness.features(self, outDir: dir) }
        #endif
        // Saved every half minute too, so a crash or power cut loses little.
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveSession() }
        }
        RunLoop.main.add(t, forMode: .common)
        autosave = t
        launched = true
        runPendingRequests()
        startBroadcasting()
    }

    // MARK: Requests from other apps (videogrid:// links)

    /// The window requests go to: the one in front, else the newest.
    private var activeGrid: GridWindowController? {
        grids.first { $0.window?.isMainWindow == true } ?? grids.first { $0.window?.isKeyWindow == true } ?? grids.last
    }

    private func handle(_ request: RemoteRequest) {
        guard launched, let grid = activeGrid else { pendingRequests.append(request); return }
        grid.receive(request.files, screen: request.screen, play: request.play)
    }

    private func runPendingRequests() {
        guard launched, activeGrid != nil, !pendingRequests.isEmpty else { return }
        let waiting = pendingRequests
        pendingRequests = []
        waiting.forEach(handle)
    }

    /// Tells other apps (DTP) which screens the front window has, whenever that changes.
    private func startBroadcasting() {
        DistributedNotificationCenter.default().addObserver(
            forName: ScreenBroadcast.hello, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { ScreenBroadcast.publish(self?.activeGrid, force: true) }
        }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { ScreenBroadcast.publish(self?.activeGrid) }
        }
        RunLoop.main.add(t, forMode: .common)
        broadcast = t
        ScreenBroadcast.publish(activeGrid, force: true)
    }

    // MARK: Windows

    /// Settings → Windows: how many windows, with which layouts.
    private func openDefaultWindows() {
        let count = Prefs.windowCount
        let frames = Self.frames(forWindows: count)
        for i in 0..<count { openGrid(Prefs.layout(forWindow: i), frame: frames[i]) }
    }

    /// One window per display while there are enough displays; otherwise the windows share the
    /// main display in a grid.
    static func frames(forWindows n: Int) -> [NSRect?] {
        guard n > 1 else { return [nil] }
        let screens = NSScreen.screens
        if n <= screens.count {
            return screens.prefix(n).map { $0.visibleFrame.insetBy(dx: $0.visibleFrame.width * 0.05,
                                                                    dy: $0.visibleFrame.height * 0.05) }
        }
        let area = (NSScreen.main ?? screens[0]).visibleFrame
        let cols = Int(Double(n).squareRoot().rounded(.up))
        let rows = (n + cols - 1) / cols
        let w = area.width / CGFloat(cols), h = area.height / CGFloat(rows)
        return (0..<n).map { i in
            NSRect(x: area.minX + CGFloat(i % cols) * w, y: area.maxY - CGFloat(i / cols + 1) * h, width: w, height: h)
                .insetBy(dx: 4, dy: 4)
        }
    }

    // MARK: Session

    /// Remembers every window, its layout and each tile's playlist and place in it.
    private func saveSession() {
        guard !grids.isEmpty else { return }
        SavedSession(windows: grids.map { $0.snapshot() }).save()
    }

    /// Returns false when there was nothing to resume.
    private func restoreSession() -> Bool {
        guard let session = SavedSession.load(), !session.windows.isEmpty else { return false }
        for saved in session.windows.prefix(Prefs.maxWindows) { open(saved) }
        return !grids.isEmpty
    }

    @discardableResult
    private func open(_ saved: SavedWindow, layoutOnly: Bool = false) -> GridWindowController? {
        guard let layout = try? GridLayout.parse(saved.layout) else { return nil }
        var frame: NSRect? = NSRectFromString(saved.frame)
        if let f = frame, f.width < 100 || !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(f) }) {
            frame = nil                                   // that display isn't connected now
        }
        let grid = openGrid(layout, frame: frame)
        grid.restore(saved, layoutOnly: layoutOnly)
        return grid
    }

    // MARK: Named sessions

    @objc func saveNamedSession(_ sender: Any?) {
        guard !grids.isEmpty else { NSSound.beep(); return }
        let alert = NSAlert()
        alert.messageText = "Save Session"
        alert.informativeText = "Saves \(grids.count == 1 ? "this window" : "all \(grids.count) windows") under a name. "
            + "Open it again from File → Open Session."
        let name = NSTextField(string: "")
        name.placeholderString = "Session name"
        let everything = NSButton(radioButtonWithTitle: "Everything: videos, playlists, tile sizes and all settings",
                                  target: self, action: #selector(radioPicked(_:)))
        let layoutOnly = NSButton(radioButtonWithTitle: "Just the layout: windows, tiles, names and sizes",
                                  target: self, action: #selector(radioPicked(_:)))
        everything.state = .on
        let stack = NSStackView(views: [name, everything, layoutOnly])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        name.widthAnchor.constraint(equalToConstant: 340).isActive = true
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
        alert.accessoryView = stack
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = name
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let title = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { NSSound.beep(); return }
        if SavedSessions.exists(title) {
            let ask = NSAlert()
            ask.messageText = "Replace the session “\(title)”?"
            ask.informativeText = "A session with that name is already saved."
            ask.addButton(withTitle: "Replace")
            ask.addButton(withTitle: "Cancel")
            guard ask.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            try SavedSessions.save(title, windows: grids.map { $0.snapshot() }, everything: everything.state == .on)
            Prefs.post()
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// The two radio buttons in Save Session share a parent, so AppKit switches them; nothing to do.
    @objc private func radioPicked(_ sender: NSButton) {}

    @objc func openNamedSession(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        if !openSession(named: name, replacing: true) {
            let alert = NSAlert()
            alert.messageText = "Couldn't open the session “\(name)”"
            alert.informativeText = "The file may have been moved or damaged."
            alert.runModal()
        }
    }

    /// Opens a saved session's windows; `replacing` closes the windows open now (after the new
    /// ones are up, since closing the last window quits).
    @discardableResult
    func openSession(named name: String, replacing: Bool) -> Bool {
        guard let s = SavedSessions.load(name), !s.windows.isEmpty else { return false }
        let old = replacing ? grids : []
        if s.everything { SavedSessions.apply(settings: s.settings) }
        for saved in s.windows.prefix(Prefs.maxWindows) { open(saved, layoutOnly: !s.everything) }
        for g in old { g.window?.close() }
        return true
    }

    @objc func revealSessions(_ sender: Any?) { SavedSessions.reveal() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Stop every player off the main thread before quitting (libVLC can crash if torn down mid-playback).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if !terminating { saveSession() }
        terminating = true
        autosave?.invalidate()
        broadcast?.invalidate()
        ScreenBroadcast.publish(nil, force: true)
        grids.forEach { $0.shutdown() }
        if Player.backgroundWork.wait(timeout: .now()) == .success { return .terminateNow }
        // A run-loop timer (not the main dispatch queue) so this also works when Quit was
        // triggered from inside a main-queue block.
        let deadline = Date().addingTimeInterval(3)
        let timer = Timer(timeInterval: 0.05, repeats: true) { t in
            if Player.backgroundWork.wait(timeout: .now()) == .success || Date() > deadline {
                t.invalidate()
                NSApp.reply(toApplicationShouldTerminate: true)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        return .terminateLater
    }

    /// Files opened from Finder or dropped on the Dock icon, and videogrid:// links.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme?.lowercased() == RemoteRequest.scheme {
            if let r = RemoteRequest(url) { handle(r) }
        }
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        if let grid = grids.last { grid.distribute(files) } else { pendingURLs += files }
    }

    private func showPicker() {
        if let w = picker?.window, w.isVisible { w.makeKeyAndOrderFront(nil); return }
        let p = LayoutPickerController(asSheet: false) { [weak self] layout in self?.openGrid(layout) }
        picker = p
        p.window?.center()
        p.showWindow(nil)
    }

    @discardableResult
    private func openGrid(_ layout: GridLayout, frame: NSRect? = nil) -> GridWindowController {
        let grid = GridWindowController(layout: layout)
        // Closing the last window quits, so remember it first: Resume brings it back.
        grid.onWillClose = { [weak self] in
            guard let self, !self.terminating, self.grids.count == 1 else { return }
            self.saveSession()
        }
        grid.onClose = { [weak self, weak grid] in self?.grids.removeAll { $0 === grid } }
        if let window = grid.window {
            if let frame {
                window.setFrame(frame, display: false)
            } else if let last = grids.last?.window {
                // Each new window steps down and right from the last, so none hides another.
                let topLeft = NSPoint(x: last.frame.minX, y: last.frame.maxY)
                window.setFrameTopLeftPoint(window.cascadeTopLeft(from: topLeft))
            }
        }
        grids.append(grid)
        grid.showWindow(nil)
        if !pendingURLs.isEmpty {
            // Files given at launch (command line, or opened from Finder before a window existed)
            // go in right away, so --play and the session have them.
            grid.distribute(files: MediaFiles.expand(pendingURLs))
            pendingURLs = []
        }
        runPendingRequests()
        return grid
    }

    @objc func newGridWindow(_ sender: Any?) {
        guard grids.count < Prefs.maxWindows else {
            let alert = NSAlert()
            alert.messageText = "Video Grid is set to allow \(Prefs.maxWindows == 1 ? "one window" : "\(Prefs.maxWindows) windows")"
            alert.informativeText = "Close a window, or raise the limit in Settings → Windows."
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Open Settings")
            if alert.runModal() == .alertSecondButtonReturn { SettingsWindowController.shared.show(page: 1) }
            return
        }
        showPicker()
    }

    static let repoURL = URL(string: "https://github.com/labalicious/videogrid")!

    @objc func showAbout(_ sender: Any?) {
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        center.paragraphSpacing = 6
        let body: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: center]
        let small: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: center]
        let credits = NSMutableAttributedString()
        credits.append(NSAttributedString(string: "Several videos side by side in one window.\n", attributes: body))
        credits.append(NSAttributedString(string: "By Kevin Dimond\n", attributes: body.merging(
            [.font: NSFont.systemFont(ofSize: 11, weight: .semibold)]) { $1 }))
        credits.append(NSAttributedString(string: "github.com/labalicious/videogrid\n", attributes: body.merging(
            [.link: Self.repoURL]) { $1 }))
        credits.append(NSAttributedString(string: "And built with ❤️ from Claude Code\n", attributes: body.merging(
            [.font: NSFontManager.shared.convert(.systemFont(ofSize: 11), toHaveTrait: .italicFontMask)]) { $1 }))
        credits.append(NSAttributedString(string: "Playback by libVLC \(VLC.shared.version) from VideoLAN (LGPL/GPL, source at videolan.org).",
                                          attributes: small))
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: credits,
        ])
    }

    #if VLCGRID_DEBUG
    var debugGrids: [GridWindowController] { grids }
    func debugSaveSession() { saveSession() }
    #endif

    @objc func showSettings(_ sender: Any?) { SettingsWindowController.shared.showWindow(nil) }
    @objc func openRepo(_ sender: Any?) { NSWorkspace.shared.open(Self.repoURL) }

    @objc func showShortcuts(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Video Grid Shortcuts"
        alert.informativeText = """
        Every video, whatever is selected:
        Return  Play / pause all      Right ⇧ (tap)  Mute / unmute all
        Space with no tile selected  Play / pause all

        Click a tile to select it (blue outline); Esc deselects.
        Keys below act on the selected tile:

        Space  Play / pause          S  Stop
        ← →  Back / forward 5 s (with ⇧: 1 s)
        ↑ ↓  Volume                  M  Mute
        N / P  Next / previous item
        L  Repeat: off → all → one   R  Random
        A  Set loop start   B  Set loop end   X  Clear loop
        .  or  E  Step one frame
        F  or double-click  Maximize tile (Esc to go back)

        Zoom: drag a box over the area (⇧-drag when already zoomed),
              or pinch, mouse wheel, ⌘-scroll, = and −
        Pan: drag, or two-finger scroll when zoomed
        0 or double-click: reset zoom

        File browser (⌃⌘S shows / hides): drag videos onto a screen,
              double-click to play, or right-click → Play on Screen
              (each screen shows its number while the menu is open)

        ⌘N  New grid window       ⌘,  Settings
        ⌘L  Playlist ↔ video      ⌘O  Add files to tile
        ⌥⌘P  Play / pause all     ⌥⌘R  Restart all from the start
        ⌥⌘M  Mute / unmute all    ⌥-click a speaker: hear only that tile
        ⌥⌘4 / ⌥⌘6 / ⌥⌘9  Switch to 2×2 / 3×2 / 3×3   ⇧⌘L  Custom layout
        ⌘1  Move the selected tile to position 1 (the big one)
        ⌘T  Add a tile (it takes half of the selected or biggest tile)
        Tile corner buttons: drag ✥ onto another tile to swap, × closes
        Right-click a tile: name, swap, merge with a neighbour, add a tile, close
        ⌘S  Save session (everything or just the layout)   ⌘Z  Undo
        Drag the line between two videos to resize them
              (⌥-drag moves the whole line, double-click evens them out)
        """
        alert.runModal()
    }
}

enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()

        let app = submenu(in: main, "Video Grid")
        app.addItem(withTitle: "About Video Grid", action: #selector(AppDelegate.showAbout(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Settings…", action: #selector(AppDelegate.showSettings(_:)), keyEquivalent: ",")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Video Grid", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Video Grid", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = submenu(in: main, "File")
        file.addItem(withTitle: "New Grid Window…", action: #selector(AppDelegate.newGridWindow(_:)), keyEquivalent: "n")
        file.addItem(withTitle: "Add Files to Selected Tile…", action: #selector(GridWindowController.addFilesToSelectedTile(_:)), keyEquivalent: "o")
        file.addItem(.separator())
        file.addItem(withTitle: "Save Session…", action: #selector(AppDelegate.saveNamedSession(_:)), keyEquivalent: "s")
        let sessions = NSMenu(title: "Open Session")
        sessions.delegate = SessionMenu.shared
        file.addItem(withTitle: sessions.title, action: nil, keyEquivalent: "").submenu = sessions
        file.addItem(.separator())
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let layout = submenu(in: main, "Layout")
        for (title, pattern, key) in [("2 × 2", "OO/OO", "4"), ("3 × 2", "OOO/OOO", "6"), ("3 × 3", "OOO/OOO/OOO", "9")] {
            let item = layout.addItem(withTitle: title, action: #selector(GridWindowController.applyPresetLayout(_:)), keyEquivalent: key)
            item.representedObject = pattern
            item.keyEquivalentModifierMask = [.command, .option]
        }
        layout.addItem(.separator())
        for p in LayoutPickerController.presets {
            layout.addItem(withTitle: "\(p.pattern)    \(p.label)", action: #selector(GridWindowController.applyPresetLayout(_:)), keyEquivalent: "")
                .representedObject = p.pattern
        }
        layout.addItem(.separator())
        layout.addItem(withTitle: "Custom Layout…", action: #selector(GridWindowController.changeLayout(_:)), keyEquivalent: "L")
        layout.addItem(.separator())
        layout.addItem(withTitle: "Reset Tile Sizes", action: #selector(GridWindowController.resetTileSizes(_:)), keyEquivalent: "")
        layout.addItem(withTitle: "Move Selected Tile to Position 1", action: #selector(GridWindowController.moveSelectedToFirst(_:)), keyEquivalent: "1")
        layout.addItem(withTitle: "Add Tile", action: #selector(GridWindowController.addTileToGrid(_:)), keyEquivalent: "t")
        layout.addItem(withTitle: "Name Selected Tile…", action: #selector(GridWindowController.nameSelectedTile(_:)), keyEquivalent: "")
        layout.addItem(withTitle: "Close Selected Tile", action: #selector(GridWindowController.closeSelectedTile(_:)), keyEquivalent: "")

        let edit = submenu(in: main, "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let playback = submenu(in: main, "Playback")
        playback.addItem(withTitle: "Play / Pause All", action: #selector(GridWindowController.playPauseAll(_:)), keyEquivalent: "p")
            .keyEquivalentModifierMask = [.command, .option]
        playback.addItem(withTitle: "Restart All from the Start", action: #selector(GridWindowController.restartAll(_:)), keyEquivalent: "r")
            .keyEquivalentModifierMask = [.command, .option]
        playback.addItem(withTitle: "Stop All", action: #selector(GridWindowController.stopAll(_:)), keyEquivalent: "s")
            .keyEquivalentModifierMask = [.command, .option]
        playback.addItem(withTitle: "Mute / Unmute All", action: #selector(GridWindowController.toggleMuteAll(_:)), keyEquivalent: "m")
            .keyEquivalentModifierMask = [.command, .option]
        playback.addItem(.separator())
        let every = NSMenu(title: "Every Screen in This Window")
        for (title, tag) in [("Repeat Off", 0), ("Repeat All", 1), ("Repeat One", 2), ("Random On", 3), ("Random Off", 4)] {
            if tag == 3 { every.addItem(.separator()) }
            every.addItem(withTitle: title, action: #selector(GridWindowController.setEveryScreen(_:)), keyEquivalent: "").tag = tag
        }
        playback.addItem(withTitle: every.title, action: nil, keyEquivalent: "").submenu = every
        playback.addItem(.separator())
        let output = NSMenu(title: "Sound Output")
        output.delegate = AudioMenu.shared
        playback.addItem(withTitle: output.title, action: nil, keyEquivalent: "").submenu = output
        playback.addItem(withTitle: "Silence Others When Maximized",
                         action: #selector(AudioMenu.toggleSilenceOthers(_:)), keyEquivalent: "").target = AudioMenu.shared

        let view = submenu(in: main, "View")
        view.addItem(withTitle: "Show Playlist", action: #selector(GridWindowController.togglePlaylistSelected(_:)), keyEquivalent: "l")
        view.addItem(withTitle: "Show All Playlists", action: #selector(GridWindowController.showAllPlaylists(_:)), keyEquivalent: "")
        view.addItem(withTitle: "Show All Videos", action: #selector(GridWindowController.showAllVideos(_:)), keyEquivalent: "")
        view.addItem(.separator())
        view.addItem(withTitle: "Maximize Selected Tile", action: #selector(GridWindowController.toggleMaximizeSelected(_:)), keyEquivalent: "\r")
        view.addItem(withTitle: "Zoom In", action: #selector(GridWindowController.zoomInSelected(_:)), keyEquivalent: "=")
        view.addItem(withTitle: "Zoom Out", action: #selector(GridWindowController.zoomOutSelected(_:)), keyEquivalent: "-")
        view.addItem(withTitle: "Reset Zoom", action: #selector(GridWindowController.resetZoomSelected(_:)), keyEquivalent: "0")
        view.addItem(.separator())
        view.addItem(withTitle: "Show Tile Titles", action: #selector(GridWindowController.toggleTitles(_:)), keyEquivalent: "")
        view.addItem(.separator())
        view.addItem(withTitle: "Hide File Browser", action: #selector(GridWindowController.toggleFileBrowser(_:)), keyEquivalent: "s")
            .keyEquivalentModifierMask = [.command, .control]
        for (title, tag) in [("File Browser on Left", 0), ("File Browser on Right", 1)] {
            view.addItem(withTitle: title, action: #selector(GridWindowController.setFileBrowserSide(_:)), keyEquivalent: "").tag = tag
        }
        view.addItem(.separator())
        view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.command, .control]

        let window = submenu(in: main, "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window

        let help = submenu(in: main, "Help")
        help.addItem(withTitle: "Video Grid Shortcuts", action: #selector(AppDelegate.showShortcuts(_:)), keyEquivalent: "/")
        help.addItem(withTitle: "Video Grid on GitHub", action: #selector(AppDelegate.openRepo(_:)), keyEquivalent: "")
        NSApp.helpMenu = help

        return main
    }

    private static func submenu(in main: NSMenu, _ title: String) -> NSMenu {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        item.submenu = menu
        main.addItem(item)
        return menu
    }
}

/// File → Open Session: the saved sessions, newest first.
final class SessionMenu: NSObject, NSMenuDelegate {
    static let shared = SessionMenu()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let names = SavedSessions.names()
        if names.isEmpty {
            menu.addItem(withTitle: "No Saved Sessions", action: nil, keyEquivalent: "").isEnabled = false
        }
        for name in names {
            let item = menu.addItem(withTitle: name, action: #selector(AppDelegate.openNamedSession(_:)), keyEquivalent: "")
            item.representedObject = name
            if let s = SavedSessions.load(name) {
                item.toolTip = (s.everything ? "Everything" : "Layout only") + ", " + Prefs.plural(s.windows.count, "window")
            }
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Show Saved Sessions in Finder", action: #selector(AppDelegate.revealSessions(_:)), keyEquivalent: "")
    }
}
