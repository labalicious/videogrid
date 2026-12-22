import AppKit

protocol TileViewDelegate: AnyObject {
    func tileRequestsMaximizeToggle(_ tile: TileView)
    func tileRequestsSoloAudio(_ tile: TileView)
    func tileRequestsAddFiles(_ tile: TileView)
    func tileRequestsClose(_ tile: TileView)
    /// Another tile was dragged (by its move handle) onto this one: swap the two.
    func tile(_ tile: TileView, receivedTile other: TileView)
    /// The right-click menu (name, move, merge, close).
    func tileMenu(_ tile: TileView) -> NSMenu?
}

/// The pasteboard type for dragging a whole tile to another place in the grid.
extension NSPasteboard.PasteboardType {
    static let videoGridTile = NSPasteboard.PasteboardType("local.videogrid.tile")
}

/// Small translucent label drawn over the video (tile number, file name, zoom, loop).
final class BadgeView: NSView {
    let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        layer?.cornerRadius = 4
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // clicks go to the video
}

/// Big "screen number" shown over every tile while a Play on Screen menu is open.
final class ScreenNumberView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let nameLabel = NSTextField(labelWithString: "")
    var number = 0 { didSet { label.stringValue = "\(number)" } }
    var name = "" { didSet { nameLabel.stringValue = name; nameLabel.isHidden = name.isEmpty } }
    var highlighted = false { didSet { updateColors() } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 18
        label.font = .systemFont(ofSize: 64, weight: .bold)
        label.textColor = .white
        label.alignment = .center
        nameLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        nameLabel.textColor = .white
        nameLabel.alignment = .center
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.isHidden = true
        let stack = NSStackView(views: [label, nameLabel])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
            nameLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 260),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 120),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 110),
        ])
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func updateColors() {
        layer?.backgroundColor = (highlighted ? NSColor.controlAccentColor : NSColor.black.withAlphaComponent(0.6)).cgColor
        layer?.borderWidth = 2
        layer?.borderColor = NSColor.white.withAlphaComponent(highlighted ? 0.9 : 0.35).cgColor
    }
}

/// One player in the grid: video (or playlist) on top, VLC-style controls along the bottom.
final class TileView: NSView {
    var number: Int {
        didSet { playlistView.tileNumber = number; playlistView.reload(); screenNumber.number = number; refreshBadge() }
    }
    /// The tile's own name ("Apples"), shown instead of its number. Empty: just the number.
    var name = "" {
        didSet {
            playlistView.tileName = name
            playlistView.reload()
            screenNumber.name = name
            controls.toolTip = name.isEmpty ? nil : name
            refreshBadge()
        }
    }
    /// "Apples", or "Tile 3" for a tile without a name.
    var displayName: String { name.isEmpty ? "Tile \(number)" : name }
    /// The grid hides the close button when this is the only tile.
    var canClose = true { didSet { updateControls() } }
    let player = Player()
    weak var delegate: TileViewDelegate?

    let videoView = VideoView()
    private lazy var playlistView = PlaylistView(player: player, tileNumber: number)
    private let badge = BadgeView()
    private let selectionOverlay = SelectionOverlay()
    private let screenNumber = ScreenNumberView()
    private let bar = NSVisualEffectView()
    private let controls = TileControls()
    /// Below the playlist's header (and its + − buttons) while the playlist shows.
    private lazy var controlsTop = controls.topAnchor.constraint(equalTo: topAnchor, constant: 6)
    private var hovering = false { didSet { updateControls() } }

    private var playButton: NSButton!
    private var repeatButton: NSButton!
    private var shuffleButton: NSButton!
    private var abButton: NSButton!
    private var muteButton: NSButton!
    private var playlistButton: NSButton!
    private let seekSlider = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let volumeSlider = NSSlider(value: 100, minValue: 0, maxValue: 125, target: nil, action: nil)
    private let timeLabel = NSTextField(labelWithString: "0:00 / 0:00")
    private var seekHoldUntil = Date.distantPast
    private var abPopover: NSPopover?
    private var symbols: [ObjectIdentifier: String] = [:]
    private var toggleSignature = ""

    static var showTitles = UserDefaults.standard.object(forKey: "showTitles") as? Bool ?? true

    var isSelected = false { didSet { updateBorder() } }
    /// Shows the tile's number large in the middle (while choosing a screen to send a video to).
    var showsScreenNumber = false { didSet { screenNumber.isHidden = !showsScreenNumber } }
    var screenNumberHighlighted = false {
        didSet { screenNumber.highlighted = screenNumberHighlighted; updateBorder() }
    }
    /// Tiles open showing their playlist, like VLC's main window.
    var showsPlaylist = true { didSet { applyMode() } }
    private var dropHighlight = false { didSet { updateBorder() } }

    init(number: Int) {
        self.number = number
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        buildUI()

        videoView.player = player
        player.attach(videoView)
        player.muted = Prefs.startMuted
        player.repeatMode = Prefs.defaultRepeat
        player.shuffle = Prefs.defaultShuffle
        player.onPlaylistChanged = { [weak self] in self?.playlistView.reload() }
        // Every new file starts unzoomed: the old zoom box means nothing on a different picture.
        player.onItemChanged = { [weak self] in self?.videoView.resetZoom(force: true) }
        player.onStartedPlaying = { [weak self] in self?.videoView.reapplyCrop() }
        player.onVideoOutput = { [weak self] in self?.videoView.reapplyCrop() }
        videoView.onMouseDown = { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
        }
        videoView.onSelectionChanged = { [weak self] rect in self?.selectionOverlay.selection = rect }
        videoView.onDoubleClickUnzoomed = { [weak self] in
            guard let self else { return }
            self.delegate?.tileRequestsMaximizeToggle(self)
        }
        playlistView.onPlayRequested = { [weak self] in self?.showsPlaylist = false }
        playlistView.onAddRequested = { [weak self] in
            guard let self else { return }
            self.delegate?.tileRequestsAddFiles(self)
        }

        controls.closeButton.target = self
        controls.closeButton.action = #selector(closeClicked)
        controls.grip.tile = self
        registerForDraggedTypes([.fileURL, .videoGridTile])
        NotificationCenter.default.addObserver(self, selector: #selector(prefsChanged), name: Prefs.changed, object: nil)
        applyMode()
        updateBorder()
        playlistView.reload()
        updateControls()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: UI

    private func buildUI() {
        selectionOverlay.isHidden = true
        screenNumber.isHidden = true
        screenNumber.number = number
        for v in [videoView, selectionOverlay, playlistView, badge, bar, controls, screenNumber] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        bar.material = .titlebar
        bar.blendingMode = .withinWindow
        bar.state = .active

        playButton = iconButton("play.fill", "Play / Pause (Space)", #selector(togglePlay))
        let prev = iconButton("backward.end.fill", "Previous (P)", #selector(previousItem))
        let next = iconButton("forward.end.fill", "Next (N)", #selector(nextItem))
        repeatButton = iconButton("repeat", "Repeat: off → all → one (L)", #selector(cycleRepeat))
        shuffleButton = iconButton("shuffle", "Random (R)", #selector(toggleShuffle))
        muteButton = iconButton("speaker.wave.2.fill", "Mute (M). ⌥-click to hear only this tile.", #selector(muteClicked))
        playlistButton = iconButton("list.bullet", "Playlist ↔ video (⌘L)", #selector(togglePlaylist))

        abButton = NSButton(title: "A-B", target: self, action: #selector(showABLoop))
        abButton.isBordered = false
        abButton.font = .systemFont(ofSize: 11, weight: .semibold)
        abButton.toolTip = "A→B loop. Keys: A sets start, B sets end, X clears."
        abButton.setContentHuggingPriority(.required, for: .horizontal)

        seekSlider.target = self
        seekSlider.action = #selector(seekChanged(_:))
        seekSlider.isContinuous = true
        seekSlider.controlSize = .small
        seekSlider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        seekSlider.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        seekSlider.widthAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true

        volumeSlider.target = self
        volumeSlider.action = #selector(volumeChanged(_:))
        volumeSlider.controlSize = .small
        volumeSlider.toolTip = "Volume (↑/↓)"
        volumeSlider.widthAnchor.constraint(equalToConstant: 64).isActive = true

        timeLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        timeLabel.textColor = .secondaryLabelColor
        timeLabel.setContentHuggingPriority(.required, for: .horizontal)

        let stack = NSStackView(views: [playButton, prev, next, timeLabel, seekSlider,
                                        repeatButton, shuffleButton, abButton, muteButton,
                                        volumeSlider, playlistButton])
        stack.spacing = 5
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        // On narrow tiles the least important controls drop out first.
        let drop: [(NSView, Float)] = [(volumeSlider, 500), (prev, 550), (next, 550), (shuffleButton, 600),
                                        (repeatButton, 610), (abButton, 620), (timeLabel, 650)]
        for (view, priority) in drop {
            stack.setVisibilityPriority(NSStackView.VisibilityPriority(rawValue: priority), for: view)
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(stack)

        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor),
            bar.heightAnchor.constraint(equalToConstant: 30),
            stack.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            stack.topAnchor.constraint(equalTo: bar.topAnchor),
            stack.bottomAnchor.constraint(equalTo: bar.bottomAnchor),

            videoView.leadingAnchor.constraint(equalTo: leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: trailingAnchor),
            videoView.topAnchor.constraint(equalTo: topAnchor),
            videoView.bottomAnchor.constraint(equalTo: bar.topAnchor),

            selectionOverlay.leadingAnchor.constraint(equalTo: videoView.leadingAnchor),
            selectionOverlay.trailingAnchor.constraint(equalTo: videoView.trailingAnchor),
            selectionOverlay.topAnchor.constraint(equalTo: videoView.topAnchor),
            selectionOverlay.bottomAnchor.constraint(equalTo: videoView.bottomAnchor),

            playlistView.leadingAnchor.constraint(equalTo: leadingAnchor),
            playlistView.trailingAnchor.constraint(equalTo: trailingAnchor),
            playlistView.topAnchor.constraint(equalTo: topAnchor),
            playlistView.bottomAnchor.constraint(equalTo: bar.topAnchor),

            badge.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            badge.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            badge.trailingAnchor.constraint(lessThanOrEqualTo: controls.leadingAnchor, constant: -6),

            controlsTop,
            controls.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),

            screenNumber.centerXAnchor.constraint(equalTo: centerXAnchor),
            screenNumber.centerYAnchor.constraint(equalTo: videoView.centerYAnchor),
        ])
    }

    private func iconButton(_ symbol: String, _ tip: String, _ action: Selector) -> NSButton {
        let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip) ?? NSImage(),
                         target: self, action: action)
        b.isBordered = false
        b.toolTip = tip
        b.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        b.setContentHuggingPriority(.required, for: .horizontal)
        b.widthAnchor.constraint(equalToConstant: 22).isActive = true
        symbols[ObjectIdentifier(b)] = symbol
        return b
    }

    private func setSymbol(_ button: NSButton, _ symbol: String) {
        guard symbols[ObjectIdentifier(button)] != symbol else { return }
        symbols[ObjectIdentifier(button)] = symbol
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    }

    private func applyMode() {
        playlistView.isHidden = !showsPlaylist
        videoView.isHidden = showsPlaylist
        playlistButton?.contentTintColor = showsPlaylist ? .controlAccentColor : nil
        controlsTop.constant = showsPlaylist ? 34 : 6
        refreshBadge()
    }

    /// Move and close buttons in the top corner, while the pointer is over the tile.
    private func updateControls() {
        let show = hovering && Prefs.tileControls
        controls.isHidden = !show
        controls.closeButton.isHidden = !canClose
    }

    @objc private func prefsChanged() { updateControls() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingAreas.isEmpty {
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    @objc private func closeClicked() { delegate?.tileRequestsClose(self) }

    override func menu(for event: NSEvent) -> NSMenu? { delegate?.tileMenu(self) }

    private func updateBorder() {
        let green = dropHighlight || screenNumberHighlighted
        layer?.borderWidth = (isSelected || green) ? (screenNumberHighlighted ? 4 : 2) : 0
        layer?.borderColor = (green ? NSColor.systemGreen : NSColor.controlAccentColor).cgColor
    }

    // MARK: Timer

    func tick() {
        player.tick()
        videoView.applyPendingCrop()

        setSymbol(playButton, player.isPlaying ? "pause.fill" : "play.fill")
        let text = "\(TimeFormat.string(ms: player.time)) / \(TimeFormat.string(ms: player.length))"
        if timeLabel.stringValue != text { timeLabel.stringValue = text }
        let canSeek = player.length > 0 && player.hasActiveMedia
        if seekSlider.isEnabled != canSeek { seekSlider.isEnabled = canSeek }
        if Date() > seekHoldUntil {
            let pos = Double(player.position)
            if abs(seekSlider.doubleValue - pos) > 0.0005 { seekSlider.doubleValue = pos }
        }
        refreshToggles()
        refreshBadge()
    }

    private func refreshToggles() {
        let signature = "\(player.repeatMode.rawValue)|\(player.shuffle)|\(player.muted)|\(player.volume)|\(player.loopA != nil)|\(player.loopActive)"
        guard signature != toggleSignature else { return }
        toggleSignature = signature
        setSymbol(repeatButton, player.repeatMode == .one ? "repeat.1" : "repeat")
        repeatButton.contentTintColor = player.repeatMode == .off ? nil : .controlAccentColor
        shuffleButton.contentTintColor = player.shuffle ? .controlAccentColor : nil
        setSymbol(muteButton, player.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
        muteButton.contentTintColor = player.muted ? .systemOrange : nil
        if volumeSlider.integerValue != player.volume { volumeSlider.integerValue = player.volume }
        abButton.contentTintColor = player.loopActive ? .controlAccentColor
            : (player.loopA != nil ? .systemYellow : nil)
    }

    private func refreshBadge() {
        var parts: [String] = []
        if Self.showTitles {
            parts.append(name.isEmpty ? "\(number)" : name)
            if let url = player.currentURL { parts.append(url.lastPathComponent) }
        }
        if player.lastError { parts.append("⚠︎ can't play this file") }
        if videoView.zoom > 1.001 { parts.append(String(format: "%.1f×", videoView.zoom)) }
        if player.loopActive, let a = player.loopA, let b = player.loopB {
            parts.append("A→B \(TimeFormat.string(ms: a))–\(TimeFormat.string(ms: b))")
        }
        let text = parts.joined(separator: "  ·  ")
        if badge.label.stringValue != text { badge.label.stringValue = text }
        let hidden = showsPlaylist || text.isEmpty
        if badge.isHidden != hidden { badge.isHidden = hidden }
    }

    // MARK: Actions

    @objc func togglePlay() {
        if player.togglePlayPause() { showsPlaylist = false }
    }

    func startPlayback() {
        if player.play() { showsPlaylist = false }
    }

    func restartPlayback() {
        if player.restart() { showsPlaylist = false }
    }

    @objc private func previousItem() { player.previous() }
    @objc private func nextItem() { player.next() }

    /// Repeat and random for this screen (from Settings or the Playback menu).
    func setPlayback(repeat mode: RepeatMode?, shuffle: Bool?) {
        if let mode { player.repeatMode = mode }
        if let shuffle { player.shuffle = shuffle }
        refreshToggles()
    }

    @objc private func cycleRepeat() {
        player.repeatMode = player.repeatMode.next
        refreshToggles()
    }

    @objc private func toggleShuffle() {
        player.shuffle.toggle()
        refreshToggles()
    }

    @objc private func seekChanged(_ sender: NSSlider) {
        seekHoldUntil = Date().addingTimeInterval(0.4)
        player.seek(toPosition: Float(sender.doubleValue))
    }

    @objc private func volumeChanged(_ sender: NSSlider) {
        player.volume = sender.integerValue
        if player.muted && player.volume > 0 { player.muted = false }
        refreshToggles()
    }

    private func adjustVolume(_ delta: Int) {
        player.volume = min(125, max(0, player.volume + delta))
        if player.muted { player.muted = false }
        refreshToggles()
    }

    func setMuted(_ muted: Bool) {
        player.muted = muted
        refreshToggles()
    }

    @objc private func muteClicked() {
        if NSApp.currentEvent?.modifierFlags.contains(.option) == true {
            delegate?.tileRequestsSoloAudio(self)
        } else {
            setMuted(!player.muted)
        }
    }

    @objc func togglePlaylist() { showsPlaylist.toggle() }

    @objc private func showABLoop() {
        if let p = abPopover, p.isShown { p.close(); return }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = ABLoopViewController(player: player)
        popover.show(relativeTo: abButton.bounds, of: abButton, preferredEdge: .maxY)
        abPopover = popover
    }

    func add(_ urls: [URL], autoplay: Bool) {
        guard !urls.isEmpty else { return }
        let first = player.items.count
        player.append(urls)
        if autoplay && !player.isPlaying {
            player.play(index: first)
            showsPlaylist = false
        }
    }

    /// Adds the files and starts the first of them now, even if something else is playing.
    func playNow(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let first = player.items.count
        player.append(urls)
        player.play(index: first)
        showsPlaylist = false
    }

    // MARK: Saving and restoring

    func snapshot(mutedByApp: Bool) -> SavedTile {
        SavedTile(items: player.items.map(\.path), current: player.currentIndex, time: player.resumeTime,
                  playing: player.isPlaying, repeatMode: player.repeatMode.rawValue, shuffle: player.shuffle,
                  volume: player.volume, muted: player.muted && !mutedByApp, showsPlaylist: showsPlaylist, name: name)
    }

    func restore(_ s: SavedTile) {
        if let n = s.name { name = n }
        player.repeatMode = RepeatMode(rawValue: s.repeatMode) ?? .off
        player.restore(items: s.items.map { URL(fileURLWithPath: $0) }, current: s.current, time: s.time)
        player.shuffle = s.shuffle
        player.volume = s.volume
        player.muted = s.muted
        showsPlaylist = s.showsPlaylist || player.items.isEmpty
        refreshToggles()
        if s.playing { startPlayback() }
    }

    /// Name of what this tile is playing (or has queued first), for menus.
    var currentTitle: String? {
        (player.currentURL ?? player.items.first)?.lastPathComponent
    }

    func shutdown() {
        abPopover?.close()
        player.shutdown(keepAlive: videoView)
    }

    // MARK: Keyboard (acts on the selected tile)

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func keyDown(with event: NSEvent) {
        if !handleKey(event) { super.keyDown(with: event) }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        let shift = event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case 49: togglePlay(); return true                                   // space
        case 123: player.seek(by: shift ? -1000 : -5000); return true        // ←
        case 124: player.seek(by: shift ? 1000 : 5000); return true          // →
        case 126: adjustVolume(5); return true                               // ↑
        case 125: adjustVolume(-5); return true                              // ↓
        default: break
        }
        switch event.charactersIgnoringModifiers?.lowercased() ?? "" {
        case "m": setMuted(!player.muted)
        case "n": player.next()
        case "p": player.previous()
        case "s": player.stop()
        case "l": cycleRepeat()
        case "r": toggleShuffle()
        case "a": player.markA(); refreshToggles()
        case "b": player.markB(); refreshToggles()
        case "x": player.clearLoop(); refreshToggles()
        case ".", "e": player.nextFrame()
        case "0": videoView.resetZoom()
        case "=", "+": videoView.zoom(by: 1.25)
        case "-": videoView.zoom(by: 0.8)
        case "f": delegate?.tileRequestsMaximizeToggle(self)
        default: return false
        }
        return true
    }

    // MARK: Drag & drop onto the video area: add and play

    /// The tile being dragged here by its move handle (not this one).
    private func draggedTile(_ sender: NSDraggingInfo) -> TileView? {
        guard let t = (sender.draggingSource as? TileGrip)?.tile, t !== self else { return nil }
        return t
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingPasteboard.types?.contains(.videoGridTile) == true {
            guard draggedTile(sender) != nil else { return [] }
            dropHighlight = true
            return .move
        }
        guard !MediaFiles.urls(from: sender.draggingPasteboard).isEmpty else { return [] }
        dropHighlight = true
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { dropHighlight = false }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropHighlight = false
        if sender.draggingPasteboard.types?.contains(.videoGridTile) == true {
            guard let other = draggedTile(sender) else { return false }
            delegate?.tile(self, receivedTile: other)
            return true
        }
        let urls = MediaFiles.urls(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        MediaFiles.expand(urls) { [weak self] files in
            if !files.isEmpty { self?.dropped(files) }
        }
        return true
    }

    /// Dropping on a screen plays the new video now (unless Settings says to queue it).
    func dropped(_ files: [URL]) {
        if Prefs.dropPlaysNow { playNow(files) } else { add(files, autoplay: true) }
    }
}

/// The move handle and close button in a tile's top corner.
final class TileControls: NSView {
    let grip = TileGrip()
    let closeButton = NSButton()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        layer?.cornerRadius = 6
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close tile")
        closeButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .bold)
        closeButton.isBordered = false
        closeButton.contentTintColor = .white
        closeButton.toolTip = "Close this tile. The tiles next to it take its space."
        let stack = NSStackView(views: [grip, closeButton])
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 2, left: 4, bottom: 2, right: 4)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            grip.widthAnchor.constraint(equalToConstant: 22), grip.heightAnchor.constraint(equalToConstant: 22),
            closeButton.widthAnchor.constraint(equalToConstant: 22), closeButton.heightAnchor.constraint(equalToConstant: 22),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

/// Drag this onto another tile to swap the two, videos and all.
final class TileGrip: NSView, NSDraggingSource {
    weak var tile: TileView?
    private let image = NSImageView()

    init() {
        super.init(frame: .zero)
        image.image = NSImage(systemSymbolName: "arrow.up.and.down.and.arrow.left.and.right", accessibilityDescription: "Move tile")
        image.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .bold)
        image.contentTintColor = .white
        image.translatesAutoresizingMaskIntoConstraints = false
        addSubview(image)
        NSLayoutConstraint.activate([
            image.centerXAnchor.constraint(equalTo: centerXAnchor),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        toolTip = "Drag onto another tile to swap places with it"
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        guard let tile else { return }
        let item = NSPasteboardItem()
        item.setString("\(tile.number)", forType: .videoGridTile)
        let dragItem = NSDraggingItem(pasteboardWriter: item)
        let picture = Self.picture(tile.displayName)
        let p = convert(event.locationInWindow, from: nil)
        dragItem.setDraggingFrame(NSRect(x: p.x - picture.size.width / 2, y: p.y - picture.size.height / 2,
                                         width: picture.size.width, height: picture.size.height), contents: picture)
        beginDraggingSession(with: [dragItem], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    /// A small label of the tile's name, shown under the pointer while dragging.
    private static func picture(_ text: String) -> NSImage {
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14, weight: .semibold),
                                                    .foregroundColor: NSColor.white]
        let size = (text as NSString).size(withAttributes: attrs)
        let box = NSSize(width: ceil(size.width) + 24, height: ceil(size.height) + 12)
        return NSImage(size: box, flipped: false) { r in
            NSColor.controlAccentColor.withAlphaComponent(0.9).setFill()
            NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8).fill()
            (text as NSString).draw(at: NSPoint(x: 12, y: 6), withAttributes: attrs)
            return true
        }
    }
}
