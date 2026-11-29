import AppKit
import NetFS

// MARK: - Saved session (Settings → Windows → "Resume where I left off")

struct SavedTile: Codable {
    var items: [String]
    var current: Int?
    var time: Int64
    var playing: Bool
    var repeatMode: Int
    var shuffle: Bool
    var volume: Int
    var muted: Bool
    var showsPlaylist: Bool
    /// The tile's name; nil in sessions saved before tiles had names.
    var name: String? = nil
}

struct SavedWindow: Codable {
    var layout: String
    var frame: String
    var tiles: [SavedTile]
    /// Dragged tile sizes (the weights of each split, outermost first); nil: even sizes.
    var sizes: [[Double]]? = nil
}

struct SavedSession: Codable {
    var windows: [SavedWindow]

    private static let key = "session"

    static func load() -> SavedSession? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SavedSession.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}

// MARK: - Named sessions (File → Save Session…)

/// Sessions saved by name, one file each in ~/Library/Application Support/Video Grid/Sessions.
/// "Everything" keeps the videos, playlists, tile sizes and all settings; "layout only" keeps the
/// windows, their layouts, tile names and sizes.
enum SavedSessions {
    struct Loaded {
        let windows: [SavedWindow]
        let everything: Bool
        let settings: [String: Any]
    }

    static let fileExtension = "videogrid"
    /// Settings that a session never carries: the resume session itself, statistics, and system keys.
    private static let skipped: Set<String> = ["session", "stats", "statsEnabled", "launch", "launchSession"]

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Video Grid/Sessions", isDirectory: true)
    }

    /// Saved session names, most recently saved first.
    static func names() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        var found: [(name: String, date: Date)] = []
        for f in files where f.pathExtension == fileExtension {
            let values = try? f.resourceValues(forKeys: [.contentModificationDateKey])
            found.append((f.deletingPathExtension().lastPathComponent, values?.contentModificationDate ?? .distantPast))
        }
        found.sort { a, b in
            if a.date != b.date { return a.date > b.date }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return found.map { $0.name }
    }

    static func url(_ name: String) -> URL {
        // Slashes and colons can't be in a file name.
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return folder.appendingPathComponent(safe).appendingPathExtension(fileExtension)
    }

    static func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url(name).path) }

    static func save(_ name: String, windows: [SavedWindow], everything: Bool) throws {
        var list = windows
        if !everything {
            list = list.map { w in
                var w = w
                w.tiles = w.tiles.map { t in
                    SavedTile(items: [], current: nil, time: 0, playing: false, repeatMode: 0, shuffle: false,
                              volume: 100, muted: false, showsPlaylist: false, name: t.name)
                }
                return w
            }
        }
        var plist: [String: Any] = [
            "version": 1,
            "kind": everything ? "everything" : "layout",
            "windows": try JSONEncoder().encode(list),
        ]
        if everything { plist["settings"] = currentSettings() }
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: url(name), options: .atomic)
    }

    static func load(_ name: String) -> Loaded? {
        guard let data = try? Data(contentsOf: url(name)),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let json = plist["windows"] as? Data,
              let windows = try? JSONDecoder().decode([SavedWindow].self, from: json) else { return nil }
        return Loaded(windows: windows, everything: plist["kind"] as? String != "layout",
                      settings: plist["settings"] as? [String: Any] ?? [:])
    }

    /// Video Grid's own settings (not the resume session, statistics or macOS's keys).
    private static func currentSettings() -> [String: Any] {
        let all = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "local.videogrid") ?? [:]
        return all.filter { !skipped.contains($0.key) && !$0.key.hasPrefix("NS") && !$0.key.hasPrefix("Apple") }
    }

    /// Puts a session's settings back, then tells everything to redraw.
    static func apply(settings: [String: Any]) {
        let d = UserDefaults.standard
        for (k, v) in settings where !skipped.contains(k) && !k.hasPrefix("NS") && !k.hasPrefix("Apple") { d.set(v, forKey: k) }
        TileView.showTitles = d.object(forKey: "showTitles") as? Bool ?? true
        Prefs.applyLook()
        Speakers.refresh()
        Prefs.post()
        NotificationCenter.default.post(name: GridWindowController.browserSideChanged, object: nil)
    }

    static func reveal() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
}

// MARK: - The file browser's starting folder

/// Finds the folder a new file browser opens in. If the chosen folder is on a server that isn't
/// connected or a drive that's unplugged, the browser opens the home folder instead, and
/// Video Grid quietly tries to reconnect the server (using passwords saved in the keychain).
enum StartFolder {
    /// Posted when the starting folder's server has been reconnected.
    static let reconnected = Notification.Name("VideoGridStartFolderReconnected")

    private static let serverKey = "browserRootServer"     // smb://… address of the folder's server
    private static let volumeKey = "browserRootVolume"     // where that server was mounted, e.g. /Volumes/Media
    private static var tried = false

    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// Remembers which server (if any) holds the folder, so it can be reconnected later.
    static func remember(_ url: URL) {
        let d = UserDefaults.standard
        let v = try? url.resourceValues(forKeys: [.volumeURLForRemountingKey, .volumeURLKey, .volumeIsLocalKey])
        if v?.volumeIsLocal == false, let server = v?.volumeURLForRemounting, let volume = v?.volume {
            d.set(server.absoluteString, forKey: serverKey)
            d.set(volume.path, forKey: volumeKey)
        } else {
            d.removeObject(forKey: serverKey)
            d.removeObject(forKey: volumeKey)
        }
    }

    /// Where to open now, and whether that's the home-folder stand-in.
    static func resolve() -> (url: URL, isFallback: Bool) {
        let wanted = Prefs.browserFolder
        if isAvailable(wanted) { return (wanted, false) }
        if let moved = onRemountedVolume(), isAvailable(moved) { return (moved, false) }
        return (home, true)
    }

    /// The folder is there now. Checks the volume list first, so a disconnected server
    /// never makes us wait on the network.
    static func isAvailable(_ url: URL) -> Bool {
        let parts = url.standardizedFileURL.pathComponents      // ["/", "Volumes", "Media", …]
        if parts.count >= 3, parts[1] == "Volumes" {
            let volume = "/Volumes/" + parts[2]
            let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: []) ?? []
            guard mounted.contains(where: { $0.standardizedFileURL.path == volume }) else { return false }
        }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    /// The same server can come back under another name (/Volumes/Media-1). Finds the folder there.
    private static func onRemountedVolume() -> URL? {
        let d = UserDefaults.standard
        guard let server = d.string(forKey: serverKey), let oldVolume = d.string(forKey: volumeKey) else { return nil }
        let keys: [URLResourceKey] = [.volumeURLForRemountingKey]
        for volume in FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: []) ?? [] {
            guard (try? volume.resourceValues(forKeys: Set(keys)))?.volumeURLForRemounting?.absoluteString == server
            else { continue }
            return moved(Prefs.browserFolder, from: oldVolume, to: volume.path)
        }
        return nil
    }

    private static func moved(_ url: URL, from oldVolume: String, to newVolume: String) -> URL? {
        let path = url.standardizedFileURL.path
        guard path == oldVolume || path.hasPrefix(oldVolume + "/") else { return nil }
        return URL(fileURLWithPath: newVolume + path.dropFirst(oldVolume.count), isDirectory: true)
    }

    /// Called once at launch. If the starting folder's server isn't connected, try to connect it
    /// without asking for anything; on success, open browsers that fell back to home switch over.
    static func reconnectIfNeeded() {
        guard !tried else { return }
        tried = true
        let d = UserDefaults.standard
        // Reachable now: note its server, so it can be reconnected on a later launch.
        if isAvailable(Prefs.browserFolder) { remember(Prefs.browserFolder); return }
        guard onRemountedVolume() == nil,
              let serverString = d.string(forKey: serverKey), let server = URL(string: serverString),
              let oldVolume = d.string(forKey: volumeKey) else { return }
        let open = NSMutableDictionary()
        open[kNAUIOptionKey] = kNAUIOptionNoUI          // no password or error dialogs at launch
        var request: AsyncRequestID?
        NetFSMountURLAsync(server as CFURL, nil, nil, nil, open, nil, &request, .main) { status, _, mountpoints in
            guard status == 0 else { return }
            let mounted = (mountpoints as? [String])?.first ?? oldVolume
            let target = moved(Prefs.browserFolder, from: oldVolume, to: mounted) ?? Prefs.browserFolder
            guard isAvailable(target) else { return }
            NotificationCenter.default.post(name: reconnected, object: target)
        }
    }
}
