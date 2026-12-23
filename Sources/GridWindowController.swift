import AppKit

/// Lays tiles out from a GridLayout and lets the lines between them be dragged.
/// Tiles never affect the window size.
final class GridView: NSView {
    private var spec: GridLayout?
    private var tree: LayoutNode?
    private var tiles: [TileView] = []
    private var dividers: [LayoutNode.Divider] = []
    var maximized: TileView? { didSet { needsLayout = true } }

    static let gap: CGFloat = 4
    private static let grab: CGFloat = 3       // extra grab area on each side of a gap
    private static let minTile: CGFloat = 90

    private var dragging: [LayoutNode.Divider] = []
    private var dragLast: CGFloat = 0
    private var hovered: [LayoutNode.Divider] = [] { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// `resetSizes` false keeps dragged sizes (e.g. when tiles are only swapped).
    func configure(layout: GridLayout, tiles: [TileView], resetSizes: Bool = true) {
        if resetSizes || tree == nil || spec != layout { tree = LayoutNode.build(layout) }
        spec = layout
        self.tiles = tiles
        needsLayout = true
    }

    func resetSizes() {
        tree?.resetSizes()
        needsLayout = true
    }

    /// The dragged sizes, for saving; setting them back only works on the same layout.
    var sizes: [[Double]] {
        get { tree?.allWeights ?? [] }
        set { tree?.setAllWeights(newValue); needsLayout = true }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        dividers = []
        defer { window?.invalidateCursorRects(for: self); needsDisplay = true }
        guard let tree else { return }
        if let m = maximized, tiles.contains(where: { $0 === m }) {
            for t in tiles { t.isHidden = t !== m }
            m.frame = bounds
            return
        }
        var frames: [Int: CGRect] = [:]
        tree.layout(in: bounds, gap: Self.gap, frames: &frames, dividers: &dividers)
        for (i, tile) in tiles.enumerated() {
            tile.isHidden = false
            tile.frame = frames[i] ?? .zero
        }
    }

    // MARK: Dividers

    private func hitZone(_ d: LayoutNode.Divider) -> CGRect {
        d.axis == .columns ? d.rect.insetBy(dx: -Self.grab, dy: 0) : d.rect.insetBy(dx: 0, dy: -Self.grab)
    }

    private func divider(at p: CGPoint) -> LayoutNode.Divider? {
        dividers.first { hitZone($0).contains(p) }
    }

    /// With ⌥, every divider on the same line moves together (like a plain grid line).
    private func group(for d: LayoutNode.Divider, wholeLine: Bool) -> [LayoutNode.Divider] {
        guard wholeLine else { return [d] }
        return dividers.filter { $0.axis == d.axis && abs($0.position - d.position) < 1.5 }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let sv = superview else { return super.hitTest(point) }
        let p = convert(point, from: sv)
        if maximized == nil, divider(at: p) != nil { return self }
        return super.hitTest(point)
    }

    override func resetCursorRects() {
        guard maximized == nil else { return }
        for d in dividers {
            addCursorRect(hitZone(d), cursor: d.axis == .columns ? .resizeLeftRight : .resizeUpDown)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let wholeLine = event.modifierFlags.contains(.option)
        let next = divider(at: p).map { group(for: $0, wholeLine: wholeLine) } ?? []
        if next.map(\.rect) != hovered.map(\.rect) { hovered = next }
    }

    override func mouseExited(with event: NSEvent) { if dragging.isEmpty { hovered = [] } }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let d = divider(at: p) else { return super.mouseDown(with: event) }
        let line = group(for: d, wholeLine: event.modifierFlags.contains(.option))
        if event.clickCount == 2 {                  // double-click: make the neighbours equal again
            line.forEach { $0.node.equalize($0.index) }
            needsLayout = true
            return
        }
        dragging = line
        hovered = line
        dragLast = d.axis == .columns ? p.x : p.y
    }

    override func mouseDragged(with event: NSEvent) {
        guard let first = dragging.first else { return }
        let p = convert(event.locationInWindow, from: nil)
        let now = first.axis == .columns ? p.x : p.y
        let delta = now - dragLast
        guard delta != 0 else { return }
        dragLast = now
        for d in dragging { d.node.moveDivider(d.index, by: delta, minSize: Self.minTile) }
        needsLayout = true
        layoutSubtreeIfNeeded()
        // Keep highlighting the dragged line(s) at their new place.
        hovered = dividers.filter { nd in dragging.contains { $0.node === nd.node && $0.index == nd.index } }
    }

    override func mouseUp(with event: NSEvent) {
        dragging = []
        mouseMoved(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.08, alpha: 1).setFill()
        bounds.fill()
        NSColor.controlAccentColor.setFill()
        for d in hovered { d.rect.fill() }
    }

    #if VLCGRID_DEBUG
    /// Test hook: drag the divider whose line passes nearest `point` by `delta` points.
    func debugDrag(near point: CGPoint, by delta: CGFloat, wholeLine: Bool = false) {
        guard let d = dividers.min(by: { dist($0, point) < dist($1, point) }) else { return }
        for g in group(for: d, wholeLine: wholeLine) { g.node.moveDivider(g.index, by: delta, minSize: Self.minTile) }
        hovered = group(for: d, wholeLine: wholeLine)
        needsLayout = true
    }
    private func dist(_ d: LayoutNode.Divider, _ p: CGPoint) -> CGFloat {
        let r = d.rect
        let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return hypot(dx, dy)
    }
    #endif
}

final class GridWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation, NSSplitViewDelegate,
                                  TileViewDelegate, FileBrowserDelegate {
    private let gridView = GridView()
    private let browser = FileBrowserView()
    private let split = NSSplitView()
    private let browserButton = NSButton()
    private var accessory: NSTitlebarAccessoryViewController?
    private(set) var layout: GridLayout
    private(set) var tiles: [TileView] = []
    private var selected: TileView?
    private var timer: Timer?
    private var eventMonitor: Any?
    private var rightShiftDownAt: Date?
    private var picker: LayoutPickerController?
    private var isShutDown = false
    private var arranging = false
    /// Tiles this window muted because another tile was maximized; unmuted again afterwards.
    private var mutedForMaximize: [TileView] = []
    var onWillClose: (() -> Void)?
    var onClose: (() -> Void)?

    static let browserOnRightKey = "browserOnRight"
    static let browserWidthKey = "browserWidth"
    static let browserVisibleKey = "browserVisible"
    static let browserSideChanged = Notification.Name("VideoGridBrowserSideChanged")
    private static let minBrowser: CGFloat = 170

    init(layout: GridLayout) {
        self.layout = layout
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: (screen.width * 0.85).rounded(), height: (screen.height * 0.85).rounded())
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.minSize = NSSize(width: 640, height: 360)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        split.isVertical = true
        split.dividerStyle = .thin
        window.contentView = split
        super.init(window: window)
        window.delegate = self
        split.delegate = self
        browser.delegate = self
        browser.isHidden = !Prefs.browserVisible
        setUpTitlebarButton()
        arrangeBrowser()
        window.center()           // the app delegate places it properly (each window has its own place)
        apply(layout: layout)
        startTimer()
        installEventMonitor()
        NotificationCenter.default.addObserver(self, selector: #selector(browserSideChanged),
                                               name: Self.browserSideChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyPlaybackDefaults),
                                               name: Prefs.applyPlaybackToAll, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(prefsChanged), name: Prefs.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyDefaultNames),
                                               name: Prefs.applyNamesToAll, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Layout

    func apply(layout: GridLayout) {
        self.layout = layout
        while tiles.count < layout.tiles.count {
            tiles.append(makeTile(number: tiles.count + 1))
        }
        while tiles.count > layout.tiles.count {
            let tile = tiles.removeLast()
            tile.shutdown()
            tile.removeFromSuperview()
        }
        if let s = selected, !tiles.contains(where: { $0 === s }) { deselect() }
        setMaximized(nil)
        gridView.configure(layout: layout, tiles: tiles)
        updateTitle()
        window?.undoManager?.removeAllActions(withTarget: self)
    }

    private func makeTile(number: Int) -> TileView {
        let tile = TileView(number: number)
        tile.name = Prefs.defaultTileName(number - 1)
        tile.delegate = self
        gridView.addSubview(tile)
        return tile
    }

    private func updateTitle() {
        window?.title = "Video Grid: \(layout.title)"
        for (n, t) in tiles.enumerated() {
            if t.number != n + 1 { t.number = n + 1 }
            t.canClose = TileEdit.close(n, in: layout, mode: .share) != nil
        }
    }

    // MARK: Closing, merging and moving tiles
    //
    // Each change is a TileEdit.Result: the new layout plus which old tile goes where. Tiles
    // that stay keep playing; closed ones stop. ⌘Z brings closed tiles back with their playlists.

    private func applyEdit(_ r: TileEdit.Result, actionName: String) {
        let oldLayout = layout
        let oldSizes = gridView.sizes
        let closed = tiles.indices.filter { !r.survivors.contains($0) }
        let saved = Dictionary(uniqueKeysWithValues: closed.map { ($0, tiles[$0].snapshot(mutedByApp: false)) })
        let kept = r.survivors.enumerated().map { j, old in
            old == TileEdit.newTile ? makeTile(number: j + 1) : tiles[old]
        }
        for i in closed {
            tiles[i].shutdown()
            tiles[i].removeFromSuperview()
            mutedForMaximize.removeAll { $0 === tiles[i] }
        }
        tiles = kept
        layout = r.layout
        if let s = selected, !tiles.contains(where: { $0 === s }) { deselect() }
        setMaximized(nil)
        gridView.configure(layout: layout, tiles: tiles, resetSizes: oldLayout != layout)
        updateTitle()

        guard let undo = window?.undoManager else { return }
        undo.registerUndo(withTarget: self) { me in
            // Back to the old layout: the tiles that stayed go back to their old places,
            // closed ones come back from what they had.
            guard me.layout == r.layout, me.tiles.count == r.survivors.count else { return }
            var back = [TileView?](repeating: nil, count: oldLayout.tiles.count)
            for (j, old) in r.survivors.enumerated() {
                if old == TileEdit.newTile {             // an added tile goes away again
                    me.tiles[j].shutdown()
                    me.tiles[j].removeFromSuperview()
                    me.mutedForMaximize.removeAll { $0 === me.tiles[j] }
                } else {
                    back[old] = me.tiles[j]
                }
            }
            for (i, s) in saved {
                let t = me.makeTile(number: i + 1)
                t.restore(s)
                back[i] = t
            }
            me.tiles = back.compactMap { $0 }
            me.layout = oldLayout
            me.setMaximized(nil)
            me.gridView.configure(layout: oldLayout, tiles: me.tiles, resetSizes: true)
            me.gridView.sizes = oldSizes
            me.updateTitle()
            undo.registerUndo(withTarget: me) { $0.applyEdit(r, actionName: actionName) }
            undo.setActionName(actionName)
        }
        undo.setActionName(actionName)
    }

    /// The X on a tile, or Close Tile in its menu. Asks first when it has videos (Settings → Tiles).
    func tileRequestsClose(_ tile: TileView) {
        guard let i = tiles.firstIndex(where: { $0 === tile }), tiles.count > 1, let window else { return }
        let close = { [weak self] in
            guard let self, let i = self.tiles.firstIndex(where: { $0 === tile }),
                  let r = TileEdit.close(i, in: self.layout, mode: Prefs.closeMode) else { return }
            self.applyEdit(r, actionName: "Close \(tile.displayName)")
        }
        guard Prefs.confirmCloseTile, !tile.player.items.isEmpty else { return close() }
        let alert = NSAlert()
        alert.messageText = "Close \(tile.displayName)?"
        let n = tile.player.items.count
        alert.informativeText = "Its playlist (\(Prefs.plural(n, "video"))) closes with it, and the tiles next to it take its space. "
            + "Edit → Undo brings it back."
        alert.addButton(withTitle: "Close Tile")
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don’t ask again"
        _ = i
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            if alert.suppressionButton?.state == .on { Prefs.confirmCloseTile = false }
            close()
        }
    }

    private func merge(_ tile: TileView, with other: TileView) {
        guard let a = tiles.firstIndex(where: { $0 === tile }), let b = tiles.firstIndex(where: { $0 === other }),
              let r = TileEdit.merge(a, with: b, in: layout) else { NSSound.beep(); return }
        applyEdit(r, actionName: "Merge Tiles")
    }

    /// Adds an empty tile by cutting `tile` in half. The selection stays where it was, so pressing
    /// ⌘T again with nothing selected keeps splitting the biggest tile and the grid fills evenly.
    private func addTile(next tile: TileView, side: TileEdit.Side) {
        guard let i = tiles.firstIndex(where: { $0 === tile }),
              let r = TileEdit.split(i, side: side, in: layout) else { NSSound.beep(); return }
        applyEdit(r, actionName: "Add Tile")
    }

    /// Layout → Add Tile: splits the selected tile, or the biggest one (the last of those about
    /// equally big, so a new tile goes at the end), across its longer side.
    @objc func addTileToGrid(_ sender: Any?) {
        let area = { (t: TileView) in t.frame.width * t.frame.height }
        let biggest = tiles.map(area).max() ?? 0
        guard let target = selected ?? tiles.last(where: { area($0) >= biggest * 0.97 }) else { return }
        addTile(next: target, side: target.frame.width >= target.frame.height ? .right : .below)
    }

    /// Swaps two tiles, videos, playlists and names included. Sizes stay where they were.
    private func swap(_ a: Int, _ b: Int) {
        guard a != b, tiles.indices.contains(a), tiles.indices.contains(b) else { return }
        var order = Array(tiles.indices)
        order.swapAt(a, b)
        applyEdit(TileEdit.Result(layout: layout, survivors: order), actionName: "Move Tile")
    }

    func tile(_ tile: TileView, receivedTile other: TileView) {
        guard let a = tiles.firstIndex(where: { $0 === other }), let b = tiles.firstIndex(where: { $0 === tile }) else { return }
        swap(a, b)
        select(other)
    }

    func rename(_ tile: TileView) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Name Tile \(tile.number)"
        alert.informativeText = "The name shows on the tile and in the file browser’s Play on Screen menu. Leave it empty to show just the number."
        let field = NSTextField(string: tile.name)
        field.placeholderString = "e.g. Apples"
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Name Tile")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            let old = tile.name
            tile.name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard old != tile.name, let undo = self?.window?.undoManager else { return }
            undo.registerUndo(withTarget: tile) { $0.name = old }
            undo.setActionName("Name Tile")
        }
    }

    func tileMenu(_ tile: TileView) -> NSMenu? {
        guard let i = tiles.firstIndex(where: { $0 === tile }) else { return nil }
        select(tile)
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ enabled: Bool = true, _ action: @escaping () -> Void) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(MenuAction.run(_:)), keyEquivalent: "")
            let a = MenuAction(action)
            item.target = a
            item.representedObject = a
            item.isEnabled = enabled
            return item
        }
        menu.addItem(add("Name This Tile…") { [weak self] in self?.rename(tile) })
        menu.addItem(add("Add Videos…") { [weak self] in self?.addFiles(to: tile) })
        menu.addItem(.separator())

        let move = NSMenu()
        move.autoenablesItems = false
        for (j, t) in tiles.enumerated() where j != i {
            move.addItem(add(t.name.isEmpty ? "Position \(j + 1)" : "Position \(j + 1): \(t.name)") { [weak self] in
                self?.swap(i, j)
                self?.select(tile)
            })
        }
        let moveItem = NSMenuItem(title: "Swap With", action: nil, keyEquivalent: "")
        moveItem.submenu = move
        moveItem.isEnabled = tiles.count > 1
        menu.addItem(moveItem)

        let merge = NSMenu()
        merge.autoenablesItems = false
        for c in TileEdit.mergeCandidates(i, in: layout) {
            let other = tiles[c.index]
            merge.addItem(add("\(other.displayName) (\(c.side))") { [weak self] in self?.merge(tile, with: other) })
        }
        let mergeItem = NSMenuItem(title: "Merge With", action: nil, keyEquivalent: "")
        mergeItem.submenu = merge
        mergeItem.isEnabled = merge.numberOfItems > 0
        mergeItem.toolTip = "This tile grows over the one next to it, which closes."
        menu.addItem(mergeItem)

        let addMenu = NSMenu()
        addMenu.autoenablesItems = false
        for side in TileEdit.Side.allCases {
            addMenu.addItem(add(side.title, TileEdit.split(i, side: side, in: layout) != nil) { [weak self] in
                self?.addTile(next: tile, side: side)
            })
        }
        let addItem = NSMenuItem(title: "Add Tile", action: nil, keyEquivalent: "")
        addItem.submenu = addMenu
        addItem.toolTip = "A new, empty tile takes half of this one."
        menu.addItem(addItem)
        menu.addItem(.separator())
        menu.addItem(add("Close Tile", tile.canClose) { [weak self] in self?.tileRequestsClose(tile) })
        return menu
    }

    // MARK: Selection
    //
    // A selected tile (blue outline) gets the keys: Space pauses just that video.
    // With nothing selected, Space plays/pauses every video. Esc deselects.

    private func select(_ tile: TileView) {
        if selected !== tile { selected?.isSelected = false }
        selected = tile
        tile.isSelected = true
        if let fr = window?.firstResponder as? NSView, fr.isDescendant(of: tile) { return }
        window?.makeFirstResponder(tile)
    }

    private func deselect() {
        selected?.isSelected = false
        selected = nil
        if let fr = window?.firstResponder as? NSView, tiles.contains(where: { fr.isDescendant(of: $0) }) {
            window?.makeFirstResponder(nil)
        }
    }

    private var focusIsInSelectedTile: Bool {
        guard let s = selected, let fr = window?.firstResponder as? NSView else { return false }
        return fr.isDescendant(of: s)
    }

    private func startTimer() {
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tiles.forEach { $0.tick() } }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Window-wide mouse and keys

    private func installEventMonitor() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .flagsChanged]
        ) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return consumed ? nil : event
        }
    }

    /// Returns true when the event was used up here.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window, (event.window ?? NSApp.keyWindow) === window, window.attachedSheet == nil else {
            rightShiftDownAt = nil
            return false
        }
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            rightShiftDownAt = nil
            // Any click inside a tile (buttons and playlist included) selects it;
            // a click in the file browser deselects.
            let p = gridView.convert(event.locationInWindow, from: nil)
            if gridView.bounds.contains(p),
               let tile = tiles.first(where: { !$0.isHidden && $0.frame.contains(p) }) {
                select(tile)
            } else if !browser.isHidden, browser.bounds.contains(browser.convert(event.locationInWindow, from: nil)) {
                deselect()
            }
            return false

        case .flagsChanged:
            // Tapping right Shift on its own mutes / unmutes everything.
            let rightShiftDown = event.modifierFlags.rawValue & 0x4 != 0   // NX_DEVICERSHIFTKEYMASK
            if event.keyCode == 60 && rightShiftDown {
                let others = event.modifierFlags.intersection([.command, .option, .control])
                rightShiftDownAt = others.isEmpty ? Date() : nil
            } else if event.keyCode == 60, let t = rightShiftDownAt, Date().timeIntervalSince(t) < 1 {
                rightShiftDownAt = nil
                toggleMuteAll(nil)
            } else {
                rightShiftDownAt = nil
            }
            return false

        case .keyDown:
            rightShiftDownAt = nil
            if window.firstResponder is NSText { return false }   // typing in a text field
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard mods.isEmpty else { return false }
            switch event.keyCode {
            case 36, 76:                       // Return / Enter: every video, whatever is selected
                playPauseAll(nil)
                return true
            case 49 where !focusIsInSelectedTile:   // Space with no tile selected: every video
                playPauseAll(nil)
                return true
            default:
                return false
            }

        default:
            return false
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {                      // Esc: leave maximized view, else deselect
            if gridView.maximized != nil { setMaximized(nil) } else { deselect() }
            return
        }
        if let s = selected, s.handleKey(event) { return }
        super.keyDown(with: event)
    }

    // MARK: Lifetime

    func shutdown() {
        guard !isShutDown else { return }
        isShutDown = true
        timer?.invalidate()
        timer = nil
        if let m = eventMonitor { NSEvent.removeMonitor(m) }
        eventMonitor = nil
        NotificationCenter.default.removeObserver(self)
        tiles.forEach { $0.shutdown() }
    }

    func windowWillClose(_ notification: Notification) {
        onWillClose?()
        shutdown()
        onClose?()
    }

    // MARK: File browser sidebar

    private var browserOnRight: Bool { UserDefaults.standard.bool(forKey: Self.browserOnRightKey) }

    /// Puts the browser on the preferred side of the grid.
    private func arrangeBrowser() {
        arranging = true
        defer { arranging = false }
        // Only the browser moves; the grid (and the videos playing in it) stays in the window.
        // A hidden browser is taken out of the split altogether. Left in (just hidden), the split
        // view kept drawing a thin line where its divider had been, on top of the videos.
        browser.removeFromSuperview()
        if gridView.superview !== split { split.addSubview(gridView) }
        if !browser.isHidden {
            split.addSubview(browser, positioned: browserOnRight ? .above : .below, relativeTo: gridView)
        }
        browser.setSide(left: !browserOnRight)
        split.adjustSubviews()
        applyBrowserWidth()
        updateBrowserButton()
    }

    private func applyBrowserWidth() {
        guard !browser.isHidden, split.bounds.width > 0 else { return }
        let saved = UserDefaults.standard.object(forKey: Self.browserWidthKey) as? CGFloat ?? 260
        let w = min(max(saved, Self.minBrowser), split.bounds.width / 2)
        let position = browserOnRight ? split.bounds.width - w - split.dividerThickness : w
        arranging = true
        split.setPosition(position, ofDividerAt: 0)
        arranging = false
    }

    private func setBrowserVisible(_ visible: Bool) {
        if !visible, let fr = window?.firstResponder as? NSView, fr.isDescendant(of: browser) {
            window?.makeFirstResponder(nil)
        }
        browser.isHidden = !visible
        UserDefaults.standard.set(visible, forKey: Self.browserVisibleKey)
        arrangeBrowser()
    }

    @objc private func browserSideChanged() { arrangeBrowser() }

    private func setUpTitlebarButton() {
        browserButton.bezelStyle = .texturedRounded
        browserButton.isBordered = false
        browserButton.target = self
        browserButton.action = #selector(toggleFileBrowser(_:))
        browserButton.frame = NSRect(x: 0, y: 0, width: 36, height: 24)
        browserButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
    }

    private func updateBrowserButton() {
        browserButton.image = NSImage(systemSymbolName: browserOnRight ? "sidebar.right" : "sidebar.left",
                                      accessibilityDescription: "File browser")
        browserButton.contentTintColor = browser.isHidden ? nil : .controlAccentColor
        browserButton.toolTip = browser.isHidden ? "Show the file browser (⌃⌘S)" : "Hide the file browser (⌃⌘S)"
        let side: NSLayoutConstraint.Attribute = browserOnRight ? .trailing : .leading
        guard accessory?.layoutAttribute != side, let window else { return }
        if let old = accessory, let i = window.titlebarAccessoryViewControllers.firstIndex(of: old) {
            window.removeTitlebarAccessoryViewController(at: i)
        }
        let a = NSTitlebarAccessoryViewController()
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 44, height: 28))
        browserButton.frame.origin = NSPoint(x: 4, y: 2)
        holder.addSubview(browserButton)
        a.view = holder
        a.layoutAttribute = side
        window.addTitlebarAccessoryViewController(a)
        accessory = a
    }

    func splitView(_ splitView: NSSplitView, shouldHideDividerAt dividerIndex: Int) -> Bool { browser.isHidden }
    func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool { false }
    func splitView(_ splitView: NSSplitView, shouldAdjustSizeOfSubview view: NSView) -> Bool { view !== browser }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposed: CGFloat, ofSubviewAt i: Int) -> CGFloat {
        browserOnRight ? max(proposed, splitView.bounds.width / 2) : max(proposed, Self.minBrowser)
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposed: CGFloat, ofSubviewAt i: Int) -> CGFloat {
        browserOnRight ? min(proposed, splitView.bounds.width - Self.minBrowser - splitView.dividerThickness)
                       : min(proposed, splitView.bounds.width / 2)
    }

    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard !arranging, !browser.isHidden, browser.frame.width >= Self.minBrowser - 1,
              NSApp.currentEvent?.type == .leftMouseDragged else { return }
        UserDefaults.standard.set(browser.frame.width, forKey: Self.browserWidthKey)
    }

    // MARK: FileBrowserDelegate

    var screenTitles: [String?] { tiles.map(\.currentTitle) }
    var screenNames: [String] { tiles.map(\.name) }

    func browser(_ browser: FileBrowserView, send urls: [URL], toScreen index: Int, play: Bool) {
        guard tiles.indices.contains(index) else { return }
        let tile = tiles[index]
        MediaFiles.expand(urls) { files in
            if play { tile.playNow(files) } else { tile.add(files, autoplay: false) }
        }
    }

    func browserOpen(_ browser: FileBrowserView, urls: [URL]) {
        let target = selected ?? tiles.first(where: { $0.player.items.isEmpty }) ?? tiles.first
        MediaFiles.expand(urls) { files in target?.playNow(files) }
    }

    func browserShowScreenNumbers(_ show: Bool, highlight: Int?) {
        for (i, t) in tiles.enumerated() {
            t.showsScreenNumber = show
            t.screenNumberHighlighted = show && i == highlight
        }
        gridView.displayIfNeeded()
    }

    func browserRequestsHide(_ browser: FileBrowserView) { setBrowserVisible(false) }

    // MARK: Files

    /// Files opened from Finder/Dock: one per empty tile, in order; extras go to the selected tile.
    func distribute(_ urls: [URL]) {
        MediaFiles.expand(urls) { [weak self] files in self?.distribute(files: files) }
    }

    func distribute(files: [URL], play: Bool = false) {
        guard !files.isEmpty else { return }
        var empty = tiles.filter { $0.player.items.isEmpty }
        var lastTarget: TileView?
        var started = Set<ObjectIdentifier>()
        for file in files {
            guard let target = empty.isEmpty ? (lastTarget ?? selected ?? tiles.first) : empty.removeFirst() else { return }
            // With play, each screen starts the first file it gets; the rest queue up behind it.
            if play && started.insert(ObjectIdentifier(target)).inserted {
                target.playNow([file])
            } else {
                target.add([file], autoplay: false)
            }
            lastTarget = target
        }
    }

    /// Files sent by another app: to one screen (0-based), or spread over the empty ones.
    func receive(_ urls: [URL], screen: Int?, play: Bool) {
        MediaFiles.expand(urls) { [weak self] files in
            guard let self, !files.isEmpty else { return }
            if let i = screen, self.tiles.indices.contains(i) {
                if play { self.tiles[i].playNow(files) } else { self.tiles[i].add(files, autoplay: false) }
            } else {
                self.distribute(files: files, play: play)
            }
        }
    }

    /// With a tile: add to that tile. Without: fill the empty tiles in order.
    private func addFiles(to tile: TileView?) {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.prompt = "Add"
        panel.message = tile.map { "Add videos (or folders) to \($0.displayName)" }
            ?? "Add videos (or folders). They fill the empty screens in order."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK else { return }
            if let tile {
                MediaFiles.expand(panel.urls) { tile.add($0, autoplay: false) }
            } else {
                self?.distribute(panel.urls)
            }
        }
    }

    // MARK: TileViewDelegate

    func tileRequestsMaximizeToggle(_ tile: TileView) {
        setMaximized(gridView.maximized === tile ? nil : tile)
        select(tile)
    }

    /// Shows one tile filling the window (nil: back to the grid). With the Settings option on,
    /// the other tiles go quiet meanwhile and get their sound back afterwards.
    private func setMaximized(_ tile: TileView?) {
        guard gridView.maximized !== tile else { return }
        restoreSilenced()
        gridView.maximized = tile
        if let tile, Prefs.muteOthersWhenMaximized { silenceOthers(except: tile) }
    }

    private func silenceOthers(except tile: TileView) {
        for t in tiles where t !== tile && !t.player.muted {
            t.setMuted(true)
            mutedForMaximize.append(t)
        }
    }

    private func restoreSilenced() {
        for t in mutedForMaximize where t.player.muted && tiles.contains(where: { $0 === t }) { t.setMuted(false) }
        mutedForMaximize = []
    }

    /// The maximize sound setting changed while a video is maximized: apply it now.
    @objc private func prefsChanged() {
        guard let tile = gridView.maximized else { return }
        if Prefs.muteOthersWhenMaximized {
            if mutedForMaximize.isEmpty { silenceOthers(except: tile) }
        } else {
            restoreSilenced()
        }
    }

    func tileRequestsSoloAudio(_ tile: TileView) {
        mutedForMaximize = []
        for t in tiles { t.setMuted(t !== tile) }
    }

    // MARK: Saving and restoring

    func snapshot() -> SavedWindow {
        SavedWindow(layout: layout.pattern, frame: window.map { NSStringFromRect($0.frame) } ?? "",
                    tiles: tiles.map { t in t.snapshot(mutedByApp: mutedForMaximize.contains { $0 === t }) },
                    sizes: gridView.sizes)
    }

    /// `layoutOnly`: just names and sizes, no videos (a session saved as "Layout only").
    func restore(_ saved: SavedWindow, layoutOnly: Bool = false) {
        for (tile, s) in zip(tiles, saved.tiles) {
            if layoutOnly { if let n = s.name { tile.name = n } } else { tile.restore(s) }
        }
        if let sizes = saved.sizes { gridView.sizes = sizes }
    }

    @objc private func applyPlaybackDefaults() {
        tiles.forEach { $0.setPlayback(repeat: Prefs.defaultRepeat, shuffle: Prefs.defaultShuffle) }
        tiles.forEach { $0.setMuted(Prefs.startMuted) }
        mutedForMaximize = []
    }

    func tileRequestsAddFiles(_ tile: TileView) { addFiles(to: tile) }

    // MARK: Menu actions

    @objc func addFilesToSelectedTile(_ sender: Any?) { addFiles(to: selected) }

    @objc func changeLayout(_ sender: Any?) {
        guard let window, window.attachedSheet == nil else { return }
        let p = LayoutPickerController(asSheet: true) { [weak self] layout in self?.apply(layout: layout) }
        picker = p
        window.beginSheet(p.window!) { [weak self] _ in self?.picker = nil }
    }

    @objc func applyPresetLayout(_ sender: NSMenuItem) {
        guard let pattern = sender.representedObject as? String, let l = try? GridLayout.parse(pattern) else { return }
        apply(layout: l)
    }

    /// Swap the selected tile (and its videos) into position 1, the big tile in layouts like XOO/XOO.
    @objc func moveSelectedToFirst(_ sender: Any?) {
        guard let s = selected, let i = tiles.firstIndex(where: { $0 === s }), i > 0 else { return }
        swap(0, i)
        select(s)
    }

    @objc func closeSelectedTile(_ sender: Any?) { if let s = selected { tileRequestsClose(s) } }
    @objc func nameSelectedTile(_ sender: Any?) { if let s = selected { rename(s) } }

    /// Settings → Tiles → "Apply to Open Tiles".
    @objc func applyDefaultNames() {
        for (i, t) in tiles.enumerated() { t.name = Prefs.defaultTileName(i) }
    }

    @objc func resetTileSizes(_ sender: Any?) { gridView.resetSizes() }

    @objc func toggleFileBrowser(_ sender: Any?) { setBrowserVisible(browser.isHidden) }

    /// Tag 0: left, 1: right. Applies to every window.
    @objc func setFileBrowserSide(_ sender: NSMenuItem) {
        Prefs.browserOnRight = sender.tag == 1
        NotificationCenter.default.post(name: Self.browserSideChanged, object: nil)
    }

    #if VLCGRID_DEBUG
    var debugGridView: GridView { gridView }
    var debugBrowser: FileBrowserView { browser }
    func debugSetBrowserVisible(_ v: Bool) { setBrowserVisible(v) }
    func debugKey(_ e: NSEvent) -> Bool { handle(e) }
    var debugSelectedNumber: Int? { selected?.number }
    func debugSelect(_ i: Int?) { if let i { select(tiles[i]) } else { deselect() } }
    func debugApply(_ r: TileEdit.Result) { applyEdit(r, actionName: "Test") }
    func debugSwap(_ a: Int, _ b: Int) { swap(a, b) }
    func debugMenu(_ i: Int) -> NSMenu? { tileMenu(tiles[i]) }
    #endif

    @objc func playPauseAll(_ sender: Any?) {
        if tiles.contains(where: { $0.player.isPlaying }) {
            tiles.forEach { $0.player.pause() }
        } else {
            tiles.forEach { $0.startPlayback() }
        }
    }

    @objc func restartAll(_ sender: Any?) { tiles.forEach { $0.restartPlayback() } }
    @objc func stopAll(_ sender: Any?) { tiles.forEach { $0.player.stop() } }

    @objc func toggleMuteAll(_ sender: Any?) {
        let anyAudible = tiles.contains { !$0.player.muted }
        tiles.forEach { $0.setMuted(anyAudible) }
        mutedForMaximize = []
    }

    /// Playback → Every Screen: tag 0–2 repeat off/all/one, 3 random on, 4 random off.
    @objc func setEveryScreen(_ sender: NSMenuItem) {
        switch sender.tag {
        case 0...2: tiles.forEach { $0.setPlayback(repeat: RepeatMode(rawValue: sender.tag), shuffle: nil) }
        default: tiles.forEach { $0.setPlayback(repeat: nil, shuffle: sender.tag == 3) }
        }
    }

    @objc func togglePlaylistSelected(_ sender: Any?) { selected?.togglePlaylist() }
    @objc func showAllPlaylists(_ sender: Any?) { tiles.forEach { $0.showsPlaylist = true } }
    @objc func showAllVideos(_ sender: Any?) { tiles.forEach { $0.showsPlaylist = false } }
    @objc func toggleMaximizeSelected(_ sender: Any?) {
        if let s = selected { tileRequestsMaximizeToggle(s) } else { setMaximized(nil) }
    }
    @objc func resetZoomSelected(_ sender: Any?) { selected?.videoView.resetZoom() }
    @objc func zoomInSelected(_ sender: Any?) { selected?.videoView.zoom(by: 1.25) }
    @objc func zoomOutSelected(_ sender: Any?) { selected?.videoView.zoom(by: 0.8) }

    @objc func toggleTitles(_ sender: Any?) {
        Prefs.showTitles.toggle()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(applyPresetLayout(_:)):
            let l = (item.representedObject as? String).flatMap { try? GridLayout.parse($0) }
            item.state = (l?.tiles == layout.tiles && l?.rows == layout.rows && l?.cols == layout.cols) ? .on : .off
        case #selector(setEveryScreen(_:)):
            let all: (TileView) -> Bool = item.tag <= 2
                ? { $0.player.repeatMode.rawValue == item.tag } : { $0.player.shuffle == (item.tag == 3) }
            item.state = tiles.allSatisfy(all) ? .on : .off
        case #selector(moveSelectedToFirst(_:)):
            return selected != nil && selected !== tiles.first
        case #selector(addTileToGrid(_:)):
            return !tiles.isEmpty && tiles.count < GridLayout.maxTiles
        case #selector(closeSelectedTile(_:)):
            return selected?.canClose == true
        case #selector(nameSelectedTile(_:)):
            return selected != nil
        case #selector(toggleTitles(_:)):
            item.state = TileView.showTitles ? .on : .off
        case #selector(toggleMaximizeSelected(_:)):
            item.title = gridView.maximized == nil ? "Maximize Selected Tile" : "Return to Grid"
            return selected != nil || gridView.maximized != nil
        case #selector(togglePlaylistSelected(_:)):
            item.title = (selected?.showsPlaylist ?? false) ? "Show Video" : "Show Playlist"
            return selected != nil
        case #selector(resetZoomSelected(_:)), #selector(zoomInSelected(_:)), #selector(zoomOutSelected(_:)):
            return selected != nil
        case #selector(toggleFileBrowser(_:)):
            item.title = browser.isHidden ? "Show File Browser" : "Hide File Browser"
        case #selector(setFileBrowserSide(_:)):
            item.state = (item.tag == 1) == browserOnRight ? .on : .off
        default:
            break
        }
        return true
    }
}

/// Runs a closure from a menu item (the item keeps it alive through representedObject).
final class MenuAction: NSObject {
    private let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func run(_ sender: Any?) { action() }
}
