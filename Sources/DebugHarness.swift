#if VLCGRID_DEBUG
import AppKit
import CoreAudio

/// Test-only: drives zoom on a running grid and saves pictures of the window, so zoom can be
/// checked without a person at the screen. Built only with `DEBUG=1 ./build.sh`.
/// Run with VLCGRID_TEST=<output folder> plus `--layout … --play files…`.
enum DebugHarness {
    static func run(_ grid: GridWindowController, outDir: String) {
        setlinebuf(stdout)
        func at(_ t: Double, _ f: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { f() } }
        }
        func shot(_ name: String) {
            grid.window?.contentView?.layoutSubtreeIfNeeded()
            grid.window?.display()
            guard let w = grid.window, let img = capture(windowID: CGWindowID(w.windowNumber)) else {
                print("DEBUG shot \(name): capture failed"); return
            }
            let url = URL(fileURLWithPath: outDir).appendingPathComponent("\(name).png")
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: url)
            print("DEBUG shot \(name): \(img.width)x\(img.height)")
        }
        let tiles = grid.tiles
        if ProcessInfo.processInfo.environment["VLCGRID_PREFS"] != nil {
            let b = grid.debugBrowser
            if let f = ProcessInfo.processInfo.environment["VLCGRID_FOLDER"] { b.debugShow(folder: URL(fileURLWithPath: f)) }
            let wasVisible = Prefs.browserVisible
            grid.debugSetBrowserVisible(true)
            at(2.0) { print("DEBUG names: \(b.debugCells)"); Prefs.browserStyle = .smallThumbnails }
            at(9.0) { print("DEBUG small: \(b.debugCells)"); shot("p1-small") }
            at(9.5) { Prefs.browserStyle = .largeThumbnails }
            at(11.0) { print("DEBUG large: \(b.debugCells)"); shot("p2-large") }
            at(11.5) {
                SettingsWindowController.shared.showWindow(nil)
                print("DEBUG settings size: \(SettingsWindowController.shared.debugContentSize)")
                (NSApp.delegate as? AppDelegate)?.showAbout(nil)
            }
            at(12.5) {
                for w in NSApp.windows where w.isVisible {
                    print("DEBUG window: \(w.title.isEmpty ? String(describing: type(of: w)) : w.title) \(Int(w.frame.width))x\(Int(w.frame.height))")
                    if let img = capture(windowID: CGWindowID(w.windowNumber)) {
                        let name = w.title.isEmpty ? "about" : w.title.replacingOccurrences(of: " ", with: "-")
                        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
                            .write(to: URL(fileURLWithPath: outDir).appendingPathComponent("w-\(name).png"))
                    }
                }
                Prefs.browserStyle = .names
                Prefs.browserVisible = wasVisible
            }
            at(13.5) { NSApp.terminate(nil) }
            return
        }
        if ProcessInfo.processInfo.environment["VLCGRID_SIDEBAR"] != nil {
            grid.debugSetBrowserVisible(true)
            func post(_ type: NSEvent.EventType, _ code: UInt16, _ chars: String, raw: UInt = 0) {
                let e = NSEvent.keyEvent(with: type, location: .zero,
                                         modifierFlags: NSEvent.ModifierFlags(rawValue: raw),
                                         timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: grid.window!.windowNumber, context: nil,
                                         characters: chars, charactersIgnoringModifiers: chars,
                                         isARepeat: false, keyCode: code)!
                NSApp.postEvent(e, atStart: false)
            }
            func state(_ label: String) {
                let p = tiles.map { $0.player.isPlaying ? "▶" : "‖" }.joined()
                let m = tiles.map { $0.player.muted ? "x" : "♪" }.joined()
                print("DEBUG \(label): playing \(p)  audio \(m)  selected \(grid.debugSelectedNumber.map(String.init) ?? "none")")
            }
            func geo(_ label: String) {
                let b = grid.debugBrowser, g = grid.debugGridView; g.window?.contentView?.layoutSubtreeIfNeeded()
                func r(_ f: CGRect) -> String { "x\(Int(f.minX))-\(Int(f.maxX)) w\(Int(f.width)) h\(Int(f.height))" }
                print("DEBUG geo \(label): browser \(b.isHidden ? "hidden" : r(b.frame))  grid \(r(g.frame))  rows \(b.debugRowCount)")
                print("DEBUG geo \(label): tiles \(tiles.map { r($0.frame) })")
            }
            at(3.0) { state("start") }
            at(3.2) { post(.keyDown, 49, " "); post(.keyUp, 49, " ") }                 // space, nothing selected
            at(3.8) { state("space, none selected") }
            at(4.0) { post(.keyDown, 49, " "); post(.keyUp, 49, " ") }
            at(4.6) { state("space again") }
            at(4.8) { grid.debugSelect(1); post(.keyDown, 49, " "); post(.keyUp, 49, " ") }   // tile 2 selected
            at(5.4) { state("space, tile 2 selected") }
            at(5.6) { post(.keyDown, 36, "\r"); post(.keyUp, 36, "\r") }               // return
            at(6.2) { state("return") }
            at(6.4) { post(.keyDown, 36, "\r"); post(.keyUp, 36, "\r") }
            at(7.0) { state("return again") }
            at(7.2) { post(.flagsChanged, 60, "", raw: 0x20104); post(.flagsChanged, 60, "", raw: 0x100) }  // right ⇧ tap
            at(7.6) { state("right shift") }
            at(7.8) { post(.flagsChanged, 56, "", raw: 0x20102); post(.flagsChanged, 56, "", raw: 0x100) }  // left ⇧ tap
            at(8.2) { state("left shift (should not change)") }
            at(8.4) { post(.flagsChanged, 60, "", raw: 0x20104); post(.flagsChanged, 60, "", raw: 0x100) }
            at(8.8) { state("right shift again") }
            at(9.0) { post(.keyDown, 53, "\u{1b}"); post(.keyUp, 53, "\u{1b}") }       // esc deselects
            at(9.4) { state("esc") }
            at(9.6) { tiles.forEach { $0.player.pause() }; grid.debugBrowser.debugExpandFirstFolder() }
            at(10.2) { shot("s1-sidebar-left"); geo("left") }
            at(10.4) { grid.browserShowScreenNumbers(true, highlight: 2) }
            at(11.0) { shot("s2-numbers-highlight-3"); print("DEBUG numbers: \(tiles.map { $0.showsScreenNumber }) highlighted \(tiles.map { $0.screenNumberHighlighted })") }
            at(11.2) { grid.browserShowScreenNumbers(false, highlight: nil) }
            at(11.4) {
                let item = NSMenuItem(); item.tag = 1
                grid.setFileBrowserSide(item)
            }
            at(12.0) { shot("s3-sidebar-right"); geo("right") }
            at(12.2) { grid.debugSetBrowserVisible(false) }
            at(12.8) { shot("s4-sidebar-hidden"); geo("hidden") }
            at(13.0) {
                grid.debugSetBrowserVisible(true)
                let item = NSMenuItem(); item.tag = 0
                grid.setFileBrowserSide(item)
            }
            at(13.5) {
                grid.debugBrowser.debugOpenMenu {
                    shot("s5-context-menu-open")
                    print("DEBUG menu open: numbers shown \(tiles.map { $0.showsScreenNumber })")
                    if let m = grid.debugBrowser.menu(forDebug: ()) {
                        print("DEBUG menu items: \(m.items.map(\.title)); screens: \(m.items.first?.submenu?.items.map { $0.attributedTitle?.string ?? $0.title } ?? [])")
                    }
                }
                print("DEBUG menu closed: numbers shown \(tiles.map { $0.showsScreenNumber })")
            }
            at(14.0) { NSApp.terminate(nil) }
            return
        }
        if ProcessInfo.processInfo.environment["VLCGRID_HIDEBAR"] != nil {
            // Hide and show the sidebar while the videos play (the leftover-line bug).
            grid.debugSetBrowserVisible(true)
            at(3.0) { shot("h0-shown") }
            at(3.5) { grid.debugSetBrowserVisible(false) }
            at(3.6) { shot("h1-hidden-0.1s") }
            at(4.5) { shot("h2-hidden-1s") }
            at(6.0) { shot("h3-hidden-2.5s") }
            at(6.5) { grid.debugSetBrowserVisible(true) }
            at(7.5) { shot("h4-shown-again") }
            at(8.0) { grid.debugSetBrowserVisible(false) }
            at(9.0) { shot("h5-hidden-again") }
            at(9.5) { NSApp.terminate(nil) }
            return
        }
        if ProcessInfo.processInfo.environment["VLCGRID_ADDTILE"] != nil {
            let undo = { grid.window!.undoManager! }
            func state(_ label: String) {
                let t = grid.tiles.map { "\($0.number):\($0.player.items.first?.lastPathComponent ?? "-")\($0.player.isPlaying ? "▶" : "")" }
                print("DEBUG \(label): \(grid.layout.pattern) [\(t.joined(separator: " "))] selected \(grid.debugSelectedNumber.map(String.init) ?? "none")")
            }
            func run(_ menu: NSMenu?, _ path: [String]) {
                var m = menu, item: NSMenuItem?
                for title in path { item = m?.items.first { $0.title == title }; m = item?.submenu }
                guard let item, let a = item.action else { print("DEBUG no menu item \(path)"); return }
                print("DEBUG menu \(path) enabled \(item.isEnabled)")
                NSApp.sendAction(a, to: item.target, from: item)
            }
            at(2.5) { state("start") }
            at(3.0) { grid.addTileToGrid(nil); state("⌘T, none selected") }
            at(3.5) { shot("a1-added-right-of-4") }
            at(4.0) { run(grid.debugMenu(0), ["Add Tile", "Below"]); state("tile 1 → Add Tile → Below") }
            at(4.5) { shot("a2-added-below-1") }
            at(5.0) { undo().undo(); state("undo") }
            at(5.3) { undo().undo(); state("undo again") }
            at(5.6) { undo().redo(); state("redo") }
            at(6.0) { grid.debugSelect(0); grid.addTileToGrid(nil); state("⌘T, tile 1 selected") }
            at(6.5) { shot("a3-selected-split") }
            at(7.0) {
                for p in ["O", "OO/OO", "XOO/XOO", "AAB/CDB/CEE"] {
                    let l = try! GridLayout.parse(p)
                    for side in TileEdit.Side.allCases {
                        let out = (0..<l.tiles.count).map { i in
                            TileEdit.split(i, side: side, in: l).map { "\($0.layout.pattern)\($0.survivors)" } ?? "nil"
                        }
                        print("DEBUG split \(p) \(side): \(out)")
                    }
                }
                var l = GridLayout.twoByTwo, n = 0
                while let r = TileEdit.split(l.tiles.count - 1, side: n % 2 == 0 ? .right : .below, in: l) { l = r.layout; n += 1 }
                print("DEBUG split until full: \(n) adds, \(l.tiles.count) tiles, \(l.rows)x\(l.cols)")
            }
            at(7.5) {
                undo().removeAllActions()
                grid.apply(layout: .twoByTwo)
                grid.debugSelect(nil)
                for n in 1...40 {
                    let before = grid.tiles.count
                    grid.addTileToGrid(nil)
                    grid.window?.contentView?.layoutSubtreeIfNeeded()
                    if grid.tiles.count == before { print("DEBUG repeated ⌘T stops after \(n - 1) adds: \(grid.tiles.count) tiles"); break }
                    if [1, 2, 4, 5, 8, 12].contains(n) { print("DEBUG ⌘T ×\(n): \(grid.layout.pattern)") }
                }
                print("DEBUG final grid \(grid.layout.rows)x\(grid.layout.cols), \(grid.tiles.count) tiles")
            }
            at(8.5) { shot("a4-repeated"); NSApp.terminate(nil) }
            return
        }
        if ProcessInfo.processInfo.environment["VLCGRID_RESIZE"] != nil {
            let g = grid.debugGridView
            at(3.5) { tiles.forEach { $0.player.pause() } }
            at(4.0) { shot("r0-even") }
            at(4.3) {   // line just right of tile 2, drag right 150pt
                let f = tiles[1].frame
                g.debugDrag(near: CGPoint(x: f.maxX + 2, y: f.midY), by: 150)
            }
            at(5.0) { shot("r1-top-row-only") }
            at(5.3) {   // line just right of tile 4, drag left 100pt
                let f = tiles[3].frame
                g.debugDrag(near: CGPoint(x: f.maxX + 2, y: f.midY), by: -100)
            }
            at(6.0) { shot("r2-whole-line") }
            at(6.3) {   // row divider up 150pt
                g.debugDrag(near: CGPoint(x: g.bounds.width / 2, y: g.bounds.height / 2), by: -150)
            }
            at(7.0) { shot("r3-rows") }
            at(7.5) { NSApp.terminate(nil) }
            return
        }
        if let crops = ProcessInfo.processInfo.environment["VLCGRID_CROPS"] {
            let list = crops.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
            at(3.5) { tiles.forEach { $0.player.pause() } }
            for (i, c) in list.enumerated() {
                at(4 + Double(i) * 1.5) { tiles[0].player.debugSetCrop(c) }
                at(5 + Double(i) * 1.5) { shot("crop\(i)") }
            }
            at(5.5 + Double(list.count) * 1.5) { NSApp.terminate(nil) }
            return
        }
        at(3.5) { tiles.forEach { $0.player.pause() } }
        at(4.2) {
            let b = tiles[0].videoView.bounds
            tiles[0].videoView.onSelectionChanged?(CGRect(x: b.width * 0.05, y: b.height * 0.42, width: b.width * 0.35, height: b.height * 0.08))
        }
        at(4.5) { shot("1-unzoomed"); tiles[0].videoView.onSelectionChanged?(nil) }
        at(5.0) {
            let v = tiles[0].videoView, b = v.bounds
            // A box in the left part of the (letterboxed) picture in the tall tile.
            v.zoom(toViewRect: CGRect(x: b.width * 0.05, y: b.height * 0.42, width: b.width * 0.35, height: b.height * 0.08))
            print("DEBUG tile1 box zoom -> \(v.zoom)")
        }
        at(6.5) { shot("2-box-zoom") }
        at(7.0) {
            let v = tiles[0].videoView, b = v.bounds
            v.resetZoom()
            v.setZoom(3, anchor: CGPoint(x: b.width * 0.85, y: b.height * 0.55))   // right side of picture
            let v2 = tiles[1].videoView, b2 = v2.bounds
            v2.setZoom(4, anchor: CGPoint(x: b2.width * 0.15, y: b2.height * 0.2))  // top-left area
        }
        at(8.5) { shot("3-anchor-zoom") }
        at(9.0) { grid.apply(layout: .threeByThree) }
        at(10.0) { shot("4-three-by-three") }
        at(10.5) { NSApp.terminate(nil) }
    }

    /// CGWindowListCreateImage is hidden from new SDKs but still works for the app's own windows.
    private static func capture(windowID: CGWindowID) -> CGImage? {
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let fn = unsafeBitCast(sym, to: Fn.self)
        // kCGWindowListOptionIncludingWindow = 8, kCGWindowImageBoundsIgnoreFraming = 1
        return fn(.null, 8, windowID, 1)?.takeRetainedValue()
    }
}

extension DebugHarness {
    /// VLCGRID_FEATURES=<dir>: drives two windows through zoom, drop, next, maximize and save.
    /// VLCGRID_MODE=resume only reports what was restored.
    static func features(_ app: AppDelegate, outDir: String) {
        setlinebuf(stdout)
        func at(_ t: Double, _ f: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { f() } }
        }
        func report() {
            for (i, g) in app.debugGrids.enumerated() {
                print("DEBUG window \(i + 1): '\(g.window!.title)' frame \(NSStringFromRect(g.window!.frame)) browser \(g.debugBrowser.debugRoot)")
                for t in g.tiles where !t.player.items.isEmpty || t.number == 1 {
                    print("DEBUG   tile \(t.number): \(t.player.items.map(\.lastPathComponent)) current \(t.player.currentIndex.map { "\($0)" } ?? "-") playing \(t.player.isPlaying) at \(t.player.resumeTime / 1000)s repeat \(t.player.repeatMode.rawValue) random \(t.player.shuffle) muted \(t.player.muted)")
                }
            }
        }
        /// Mean and spread of the brightness of a tile's picture, from a capture of its window.
        func picture(_ t: TileView, save name: String? = nil) -> String {
            guard let w = t.window, let img = capture(windowID: CGWindowID(w.windowNumber)) else { return "no capture" }
            let scale = CGFloat(img.width) / w.frame.width
            let r = t.videoView.convert(t.videoView.bounds, to: nil)
            let crop = CGRect(x: r.minX * scale, y: (w.frame.height - r.maxY) * scale, width: r.width * scale, height: r.height * scale)
            guard let part = img.cropping(to: crop.integral) else { return "no crop" }
            let rep = NSBitmapImageRep(cgImage: part)
            if let name {
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name + ".png"))
            }
            var sum = 0.0, sum2 = 0.0, n = 0.0
            for y in stride(from: 0, to: rep.pixelsHigh, by: 6) {
                for x in stride(from: 0, to: rep.pixelsWide, by: 6) {
                    guard let c = rep.colorAt(x: x, y: y) else { continue }
                    let l = Double(0.3 * c.redComponent + 0.59 * c.greenComponent + 0.11 * c.blueComponent)
                    sum += l; sum2 += l * l; n += 1
                }
            }
            let mean = sum / max(n, 1)
            return String(format: "brightness %.3f spread %.3f", mean, (sum2 / max(n, 1) - mean * mean).squareRoot())
        }
        if ProcessInfo.processInfo.environment["VLCGRID_MODE"] == "settings" {
            let sw = SettingsWindowController.shared
            for page in 0..<5 {
                at(1.0 + Double(page)) {
                    sw.show(page: page)
                    sw.window?.contentView?.layoutSubtreeIfNeeded()
                    sw.window?.display()
                }
                at(1.6 + Double(page)) {
                    guard let w = sw.window, let img = capture(windowID: CGWindowID(w.windowNumber)) else { return }
                    print("DEBUG settings page \(page): \(Int(w.frame.width))x\(Int(w.frame.height))")
                    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: outDir).appendingPathComponent("settings-\(page).png"))
                }
            }
            at(6.5) { NSApp.terminate(nil) }
            return
        }
        if ProcessInfo.processInfo.environment["VLCGRID_MODE"] == "tiles" {
            tiles(app, outDir: outDir, at: at)
            return
        }
        if ProcessInfo.processInfo.environment["VLCGRID_MODE"] == "speakers" {
            speakers(app, at: at)
            return
        }
        if ProcessInfo.processInfo.environment["VLCGRID_MODE"] == "resume" {
            at(5) { report(); NSApp.terminate(nil) }
            return
        }
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        let files = ((try? FileManager.default.contentsOfDirectory(at: movies, includingPropertiesForKeys: nil)) ?? [])
            .filter { MediaFiles.extensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.path < $1.path }
        guard let g = app.debugGrids.first, files.count >= 4 else { print("DEBUG setup missing"); return }
        let t0 = g.tiles[0]
        at(1.5) {
            report()
            g.tiles.forEach { $0.setMuted(false) }
            t0.setPlayback(repeat: .all, shuffle: false)
            t0.playNow([files[0]])
            g.tiles[1].playNow([files[1]])
            g.tiles[2].add([files[2]], autoplay: false)
            app.debugGrids.last?.tiles.first?.playNow([files[3]])
        }
        at(5.0) { t0.videoView.setZoom(5, anchor: CGPoint(x: 20, y: 20)) }
        at(6.5) { print("DEBUG zoomed: \(t0.videoView.zoom)x \(picture(t0))") }
        // A video of a different size, dropped while the zoomed one plays.
        let clip = ProcessInfo.processInfo.environment["VLCGRID_CLIP"].map { URL(fileURLWithPath: $0) } ?? files[3]
        at(7.0) { t0.dropped([clip]) }
        at(8.5) { print("DEBUG 1.5 s after drop: playing \(t0.player.currentURL?.lastPathComponent ?? "-") zoom \(t0.videoView.zoom)x \(picture(t0, save: "drop-1"))") }
        at(10.0) {
            print("DEBUG 3 s after drop: playing \(t0.player.currentURL?.lastPathComponent ?? "-") zoom \(t0.videoView.zoom)x \(picture(t0, save: "drop-2"))")
            t0.videoView.setZoom(5, anchor: CGPoint(x: 20, y: 20))
        }
        at(11.5) { print("DEBUG zoomed again: \(t0.videoView.zoom)x"); t0.player.next() }   // playlist advances
        at(14.5) {
            print("DEBUG after next: playing \(t0.player.currentURL?.lastPathComponent ?? "-") zoom \(t0.videoView.zoom)x \(picture(t0))")
            g.tileRequestsMaximizeToggle(t0)
            print("DEBUG maximized: muted \(g.tiles.map { $0.player.muted })")
        }
        at(15.5) {
            g.tileRequestsMaximizeToggle(t0)
            print("DEBUG back to grid: muted \(g.tiles.map { $0.player.muted })")
        }
        at(16.5) {
            g.tiles[1].player.seek(toTime: 42_000)
        }
        at(17.5) {
            report()
            app.debugSaveSession()
            let s = SavedSession.load()
            print("DEBUG saved \(s?.windows.count ?? 0) windows: \(s?.windows.map { "\($0.layout) \($0.tiles.filter { !$0.items.isEmpty }.count) filled" } ?? [])")
            NSApp.terminate(nil)
        }
    }
}

extension DebugHarness {
    /// VLCGRID_MODE=speakers: picks a test output (a private device only this process can see,
    /// playing through the current speakers), unplugs it, plugs it back, and checks where sound goes.
    static func speakers(_ app: AppDelegate, at: (Double, @escaping () -> Void) -> Void) {
        let testUID = "videogrid.test.output"
        var test: AudioObjectID = 0
        func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        }
        func plugIn() {
            var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
            var def: AudioDeviceID = 0
            var size = UInt32(MemoryLayout<AudioDeviceID>.size)
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &def)
            let realUID = Speakers.outputs().first { $0.id == def }?.uid ?? ""
            let desc: [String: Any] = [kAudioAggregateDeviceNameKey: "VG Test Output", kAudioAggregateDeviceUIDKey: testUID,
                                       kAudioAggregateDeviceIsPrivateKey: 1,
                                       kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: realUID]]]
            let err = AudioHardwareCreateAggregateDevice(desc as CFDictionary, &test)
            print("DEBUG plugged in test output: err \(err) id \(test) (through \(realUID))")
        }
        func unplug() {
            print("DEBUG unplugged test output: err \(AudioHardwareDestroyAggregateDevice(test))")
        }
        func running() -> Bool {
            var addr = address(kAudioDevicePropertyDeviceIsRunningSomewhere)
            var v: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(test, &addr, 0, nil, &size, &v) == noErr && v != 0
        }
        func report(_ what: String) {
            let tiles = app.debugGrids.first?.tiles ?? []
            let players = tiles.prefix(2).map { "\($0.player.debugDevice) \($0.player.isPlaying ? "playing" : "stopped") \($0.player.time / 1000)s" }
            print("DEBUG \(what): app wants \(Speakers.vlcDevice), test output running \(running()), players \(players)")
        }
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        let files = ((try? FileManager.default.contentsOfDirectory(at: movies, includingPropertiesForKeys: nil)) ?? [])
            .filter { MediaFiles.extensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.path < $1.path }
        guard let g = app.debugGrids.first, files.count >= 2 else { print("DEBUG setup missing"); return }
        at(1.0) {
            plugIn()
            print("DEBUG outputs: \(Speakers.outputs().map(\.name))")
            g.tiles[0].setMuted(true)
            g.tiles[0].playNow([files[0]])
        }
        at(2.5) { report("following macOS"); Prefs.setSpeakers(Speakers.outputs().first { $0.uid == testUID }) }
        at(4.5) { report("test output chosen") }
        at(5.0) { Prefs.setSpeakers(nil) }
        at(7.0) { report("back to Same as macOS"); Prefs.setSpeakers(Speakers.outputs().first { $0.uid == testUID }) }
        at(9.0) { report("chosen again"); unplug() }
        at(11.0) { report("after unplugging") }
        at(11.5) { plugIn() }
        at(14.0) {
            report("after plugging back in")
            g.tiles[1].setMuted(true)
            g.tiles[1].playNow([files[1]])       // a screen that starts playing later
        }
        at(16.5) { report("second screen playing") }
        at(17.0) {
            Prefs.setSpeakers(nil); unplug()
            g.tiles[1].setMuted(false)
            Prefs.muteOthersWhenMaximized = true
            g.tileRequestsMaximizeToggle(g.tiles[0])
            print("DEBUG maximized, silence on: muted \(g.tiles.prefix(3).map { $0.player.muted })")
            Prefs.muteOthersWhenMaximized = false
            print("DEBUG switched to keep sound: muted \(g.tiles.prefix(3).map { $0.player.muted })")
            Prefs.muteOthersWhenMaximized = true
            print("DEBUG switched back to silence: muted \(g.tiles.prefix(3).map { $0.player.muted })")
            g.tileRequestsMaximizeToggle(g.tiles[0])
            print("DEBUG back to grid: muted \(g.tiles.prefix(3).map { $0.player.muted })")
            Prefs.muteOthersWhenMaximized = false
            g.tileRequestsMaximizeToggle(g.tiles[0])
            print("DEBUG maximized, keep sound: muted \(g.tiles.prefix(3).map { $0.player.muted })")
        }
        at(18.0) { NSApp.terminate(nil) }
    }
}

extension DebugHarness {
    /// VLCGRID_MODE=tiles: merge, close, swap, undo/redo, the tile menu and named sessions.
    static func tiles(_ app: AppDelegate, outDir: String, at: (Double, @escaping () -> Void) -> Void) {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        let files = ((try? FileManager.default.contentsOfDirectory(at: movies, includingPropertiesForKeys: nil)) ?? [])
            .filter { MediaFiles.extensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.path < $1.path }
        guard let g = app.debugGrids.first, files.count >= 3 else { print("DEBUG setup missing"); return }
        func state(_ label: String) {
            let names = g.tiles.map { t in "\(t.number):\(t.displayName)[\(t.player.items.first?.lastPathComponent.prefix(10) ?? "-")]" }
            print("DEBUG \(label): \(g.layout.pattern) title '\(g.window!.title)' \(names.joined(separator: " "))")
        }
        func shot(_ name: String) {
            guard let w = g.window, let img = capture(windowID: CGWindowID(w.windowNumber)) else { return }
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name + ".png"))
        }
        let undo = { g.window!.undoManager! }
        at(1.5) {
            for i in 0..<3 { g.tiles[i].add([files[i]], autoplay: false) }
            g.tiles[4].add([files[0]], autoplay: false)
            state("start")
            print("DEBUG merge candidates of tile 2: \(TileEdit.mergeCandidates(1, in: g.layout).map { "\($0.index + 1) \($0.side)" })")
            print("DEBUG menu tile 2: \(g.debugMenu(1)?.items.map { $0.title + ($0.submenu.map { " [" + $0.items.map(\.title).joined(separator: ", ") + "]" } ?? "") } ?? [])")
            shot("t0-start")
        }
        at(2.5) {
            if let r = TileEdit.merge(1, with: 4, in: g.layout) { g.debugApply(r) }
            state("merged 2+5")
            shot("t1-merged")
        }
        at(3.5) { undo().undo(); state("undo merge") }
        at(4.0) { undo().redo(); state("redo merge") }
        at(4.5) {
            if let r = TileEdit.close(0, in: g.layout, mode: .share) { g.debugApply(r) }
            state("closed 1 (share)")
            shot("t2-closed")
        }
        at(5.0) { undo().undo(); state("undo close") }
        at(5.5) {
            if let r = TileEdit.close(3, in: g.layout, mode: .neighbour) { g.debugApply(r) }
            state("closed 4 (neighbour)")
        }
        at(6.0) { undo().undo(); undo().undo(); state("undo twice") }
        at(6.5) {
            g.debugSwap(0, 2)
            state("swap 1,3")
            undo().undo(); state("undo swap")
            var lay = GridLayout.twoByTwo
            for i in 0..<8 {   // close down to one tile, every way round
                guard let r = TileEdit.close(i % lay.tiles.count, in: lay, mode: i % 2 == 0 ? .share : .neighbour) else {
                    print("DEBUG close chain stops at \(lay.pattern)"); break
                }
                lay = r.layout
                print("DEBUG chain \(i): \(lay.pattern) survivors \(r.survivors)")
            }
            for p in ["OOO/OOO/OOO", "XOO/XOO", "OOOO/OOOO/OOOO/OOOO", "AAB/CDB/CEE"] {
                let l = try! GridLayout.parse(p)
                let out = (0..<l.tiles.count).map { i in TileEdit.close(i, in: l, mode: .share)?.layout.pattern ?? "nil" }
                print("DEBUG close each of \(p): \(out)")
            }
        }
        at(7.0) {
            try? SavedSessions.save("Debug Test", windows: [g.snapshot()], everything: true)
            try? SavedSessions.save("Debug Layout", windows: [g.snapshot()], everything: false)
            print("DEBUG sessions: \(SavedSessions.names())")
            if let l = SavedSessions.load("Debug Layout") {
                print("DEBUG layout-only: everything \(l.everything) \(l.windows.map { "\($0.layout) items \($0.tiles.map(\.items.count)) names \($0.tiles.map { $0.name ?? "" })" })")
            }
            if let e = SavedSessions.load("Debug Test") {
                print("DEBUG everything: settings keys \(e.settings.keys.sorted().prefix(12)) … \(e.settings.count) total")
            }
            if let r = TileEdit.merge(1, with: 4, in: g.layout) { g.debugApply(r) }
            state("merged before open")
            app.openSession(named: "Debug Layout", replacing: true)
        }
        at(8.5) {
            for (i, w) in app.debugGrids.enumerated() {
                print("DEBUG after open \(i): \(w.layout.pattern) names \(w.tiles.map(\.displayName)) items \(w.tiles.map { $0.player.items.count })")
            }
            app.openSession(named: "Debug Test", replacing: true)
        }
        at(10.0) {
            for (i, w) in app.debugGrids.enumerated() {
                print("DEBUG after open everything \(i): \(w.layout.pattern) items \(w.tiles.map { $0.player.items.count })")
            }
            for n in ["Debug Test", "Debug Layout"] { try? FileManager.default.removeItem(at: SavedSessions.url(n)) }
            NSApp.terminate(nil)
        }
    }
}
#endif
