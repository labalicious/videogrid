import AppKit

/// Lets other apps (DTP) send files to a screen.
///
/// Send:   videogrid://play?screen=2&file=/path/a.mp4&file=/path/b.mp4
///         videogrid://add?…   adds to the playlist without starting it
///         With no screen, the files go to the empty screens in order (then the selected one).
/// Listen: the distributed notification "local.videogrid.screens" carries the front window's
///         screens (userInfo "names" and "titles", "" for none). Post "local.videogrid.hello"
///         to have it sent again.
struct RemoteRequest {
    let files: [URL]
    let screen: Int?          // 0-based
    let play: Bool

    static let scheme = "videogrid"

    init?(_ url: URL) {
        guard url.scheme?.lowercased() == Self.scheme,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        switch (url.host ?? "").lowercased() {
        case "play": play = true
        case "add": play = false
        default: return nil
        }
        let items = parts.queryItems ?? []
        files = items.filter { $0.name == "file" }.compactMap(\.value)
            .filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: $0) }
        screen = items.first(where: { $0.name == "screen" })?.value.flatMap(Int.init).map { $0 - 1 }
        if files.isEmpty { return nil }
    }
}

enum ScreenBroadcast {
    static let screens = Notification.Name("local.videogrid.screens")
    static let hello = Notification.Name("local.videogrid.hello")

    private static var last: [String: [String]]?

    /// Posts the screens if they changed since last time (or always, with `force`).
    static func publish(_ grid: GridWindowController?, force: Bool = false) {
        let info: [String: [String]] = [
            "names": grid?.screenNames ?? [],
            "titles": grid?.screenTitles.map { $0 ?? "" } ?? [],
        ]
        guard force || info != last else { return }
        last = info
        DistributedNotificationCenter.default().postNotificationName(
            screens, object: nil, userInfo: info, deliverImmediately: true)
    }
}
