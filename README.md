<p align="center"><img src="docs/icon.png" width="128" alt="Video Grid icon"></p>

# Video Grid

Video Grid plays multiple videos side by side in one Mac window. Each tile is its own VLC-powered player with its own playlist. You choose the grid (2×2, 3×2, 3×3, or your own pattern with bigger and smaller tiles), then drag videos in.

It handles anything VLC can play (MKV, MP4, MOV, AVI, WebM, TS, and many more), and videos never resize the window.

## Features

### Layouts
- **Pick a layout on launch:** 2×2, 3×2 (3 across, 2 down), 3×3, or a custom pattern.
- **Custom patterns:** separate rows with `/`. Each `O` is its own video, and a repeated letter makes one bigger video:

  | Pattern | Result |
  |---|---|
  | `XOO/XOO` | one tall video on the left, four small ones on the right |
  | `XXO/XXO/OOO` | one large video plus five small ones |
  | `XX/OO` | one wide video on top, two below |
  | `OOOO/OOOO/OOOO/OOOO` | 4×4, sixteen videos |

- **Switch layouts any time** from the Layout menu. Every tile keeps its videos.
- **Move any tile into the big slot** with ⌘1.

### Arranging tiles
- **Add a tile:** *Layout → Add Tile* (⌘T) cuts the selected tile in half (or the biggest tile, if none is selected), and the new, empty tile takes one half. A window holds up to 16 tiles. To choose the side, right-click a tile and choose *Add Tile → Left, Right, Above* or *Below*.
- **Close a tile:** point at a tile and click the × in its corner, or right-click it and choose *Close Tile*. The other tiles in its row (or column) share the space, or, if you prefer, the tile next to it grows into the gap (Settings → Tiles). If the tile has videos in its playlist, Video Grid asks first.
- **Merge two tiles:** right-click a tile and choose *Merge With*, then the tile next to it. The first tile grows to cover both and the other one closes. In a 3×3, merging tile 2 with tile 5 makes tile 2 twice as tall.
- **Move a tile:** drag the ✥ in a tile's corner onto another tile, and the two swap places, playlists and all. Or right-click and choose *Swap With*.
- **Name tiles** such as "Apples", "Oranges" and "Pears" instead of numbers. Right-click a tile and choose *Name This Tile…*. The name shows on the tile, on its playlist, and in the file browser's *Play on Screen* menu, so you know where a video is going. Settings → Tiles can name new tiles for you.
- **Undo:** *Edit → Undo* (⌘Z) puts back a closed, merged, moved or renamed tile, with its videos, and takes away an added one.

### Saved sessions
- *File → Save Session…* (⌘S) keeps your windows under a name. Save **everything** (videos, playlists, where each video was, tile sizes and names, and all your settings), or **just the layout** (the windows, their tiles, tile sizes and names).
- *File → Open Session* lists them. Opening one replaces the windows you have open.
- Settings → General can open a saved session every time Video Grid starts.
- **Maximize one tile** to fill the window with ⌘Return, and press Esc to go back. You choose what happens to the other videos' sound: they go quiet while it's maximized and get it back afterwards, or they keep playing. Set it in Settings or with *Playback → Silence Others When Maximized*.

### Windows
- **Several grid windows at once:** *File → New Grid Window* (⌘N) opens another window with its own layout and videos. Each new window steps down and to the right, so none hides another.
- **Open several windows at launch:** say how many in Settings, and give them all the same layout or a different layout each. With more than one display, each window gets its own display.
- **Resume where you left off:** Video Grid can reopen your windows with every playlist, each video at the point where you stopped it. Or it can start fresh every time.
- **Limit:** choose the most windows Video Grid will open at once.

### Resizing
- **Drag the line between two videos** to resize them. Only the tiles touching that line change size, so dragging a line in the top row leaves the bottom row alone.
- **⌥-drag** moves the whole line across every row or column.
- **Double-click a line** to even out the two sides. *Layout → Reset Tile Sizes* restores everything.

### Playback for each tile
- Play/pause, previous/next, and a seek bar.
- **Playlist** per tile: drop files or whole folders on it, reorder by dragging, and double-click to play. Tiles open on their playlist so you can fill them right away.
- **Drop to play:** dropping a video on a screen that's already playing switches to the new video right away. It's added to that screen's playlist too. (Settings can make drops join the end of the playlist instead.)
- **Choose the speakers.** By default sound goes wherever macOS sends it, so it moves to the TV when you AirPlay or cast. Pick speakers in Settings or *Playback → Sound Output* to keep Video Grid's sound on them. If they're disconnected, sound follows macOS until they're back.
- **Repeat** (off, all, or one) and **random**. Settings chooses what new screens start with, and *Playback → Every Screen in This Window* sets them for every screen at once.
- **A-B loop:** set two points and the tile loops between them. Click the button to type exact times.
- Volume and mute for each tile.

### Zoom and pan
- **Box zoom:** drag a rectangle over part of a video and that area fills the tile.
- **Other zoom controls:** pinch, scroll wheel, or ⌘-scroll to zoom toward the pointer.
- **Pan** by dragging or two-finger scrolling when zoomed in.
- **Reset** with a double-click or `0`. Zoom also resets whenever a screen starts a different video.
- **Zoom follows the tile's shape**, so a tall tile shows a tall slice of a wide video.

### File browser sidebar
- **Folder list:** a Finder-style list of your folders and videos. Start from Movies, Downloads, Desktop, an external drive, a connected server, or any folder you choose.
- **Starting folder:** set it in Settings, or choose *Start Here in New Windows* from the folder menu. If it's on a server that isn't connected, Video Grid tries to reconnect the server using the password saved in your keychain. If it's on a drive that's unplugged, or the server can't be reached, the browser opens your home folder instead.
- **Names or thumbnails:** show files as plain names, small thumbnails beside the names, or large thumbnails that fill the sidebar's width. Thumbnails work for every format, including MKV, AVI, and WebM, which Finder can't preview; they're grabbed with VLC and cached so they appear instantly next time.
- **Drag** videos onto any tile or its playlist, or **double-click** one to play it on the selected tile.
- **Right-click** a video for **Play on Screen ▸** or **Add to Screen's Playlist ▸**. While that menu is open, every tile shows its screen number in large type, and the one you point at lights up.
- **Placement:** put the sidebar on the left or the right, drag its edge to resize it, or hide it with ⌃⌘S or the title-bar button.

### Settings
*Video Grid → Settings…* (⌘,) has five pages:
- **General:** dark, light, or system appearance, and whether each video shows its name (or number) and file name. What happens at launch: resume where you left off, open your default windows, ask for a layout, or open a saved session. It spells out what your default windows are, for example "2 windows with 9 videos in all. Window 1 is 2×2 (4 videos); Window 2 is XOO/XOO (5 videos, 1 of them bigger)". Also play statistics, which are off until you turn them on: how many times videos have played and played to the end, and your five most played videos. They're kept only on your Mac, and *Reset Statistics…* clears them.
- **Windows:** your default windows: how many to open, their layouts (the same for all or one each) and a summary of the result. Also the most windows allowed at once.
- **Tiles:** whether the move and close buttons appear when you point at a tile, what fills a closed tile's space, whether to ask before closing a tile that has videos, and names for new tiles (with a button to apply them to the tiles already open). Also where saved sessions are kept.
- **Playback:** repeat, random, and mute for new screens (with a button to apply them to every open screen), what dropping a video on a screen does, whether a maximized video silences the others or they keep playing, and which speakers to play through.
- **File Browser:** names or thumbnails, left or right, the folder it starts in, and whether new windows show it.

### Whole-window keys
| Key | Action |
|---|---|
| **Space** | Play/pause the selected tile, or every tile if none is selected |
| **Return** | Play/pause every tile, whatever is selected |
| **Right Shift** (tap) | Mute/unmute every tile |
| **Esc** | Deselect the tile (or leave a maximized tile) |
| ⌥⌘P / ⌥⌘R / ⌥⌘S / ⌥⌘M | Play/pause all, restart all, stop all, mute all |
| ⌥⌘4 / ⌥⌘6 / ⌥⌘9 | Switch to 2×2 / 3×2 / 3×3 |
| ⇧⌘L | Custom layout |
| ⌘N | New grid window |
| ⌘S | Save session |
| ⌘Z / ⇧⌘Z | Undo / redo a tile change |
| ⌘O | Add files to the selected tile |
| ⌘, | Settings |

*Help → Video Grid Shortcuts* lists every key.

### Command line
Skip the layout picker and start playing right away:

```bash
"/Applications/Video Grid.app/Contents/MacOS/VideoGrid" --layout XOO/XOO --play a.mp4 b.mkv c.mov
```

### From other apps
Other apps can send files to a screen with a `videogrid://` link. DTP uses this for its
Play in Video Grid menu.

- `videogrid://play?screen=2&file=/path/a.mp4` starts the file on screen 2 right away.
  More than one `file=` is fine; paths are percent-encoded.
- Leave out `screen` and the files go to the empty screens in order (then the selected one),
  each one playing.
- `videogrid://add?…` puts the files on the playlist without starting them.
- If Video Grid isn't open, the link opens it first. It doesn't come to the front.
- The front window's screens (names and what's playing) are announced as the distributed
  notification `local.videogrid.screens` whenever they change; post `local.videogrid.hello`
  to have them sent again.

## Requirements

- macOS 14 Sonoma or later
- A Mac with Apple silicon (M1 or later)

## Install

Download **Video Grid.dmg** from [Releases](https://github.com/labalicious/videogrid/releases) and open it. In the window that appears, drag **Video Grid** onto the **Applications** folder. It is signed and notarized by Apple, so it opens without security warnings.

## Build from source

You need the Xcode Command Line Tools (`xcode-select --install`) and [VLC](https://www.videolan.org/vlc/) installed in `/Applications`. Full Xcode isn't needed.

```bash
./build.sh            # builds build/app.noindex/Video Grid.app
./build.sh install    # also copies it to ~/Applications
./build.sh dist       # signs, notarizes, and makes build/Video Grid.dmg
```

The build copies libVLC and its plugins out of VLC.app into the bundle, so the app runs on its own and later VLC updates can't break it. Re-run the build to pick up a newer libVLC. The build goes in a `.noindex` folder so Spotlight and Launchpad list only your installed copy.

`./build.sh dist` needs a **Developer ID Application** certificate (from developer.apple.com → Certificates) and saved notarization credentials:

```bash
xcrun notarytool store-credentials videogrid-notary --apple-id YOUR_APPLE_ID --team-id YOUR_TEAM_ID
```

`SIGN_ID=- ./build.sh dist` tests the signing and packaging steps without a certificate.

The app icon is drawn in code by `Tools/make-icon.swift`, and the installer window's background (the pink arrow to Applications) by `Tools/make-dmg-background.swift`. Run either with `swift Tools/<name>.swift` to regenerate `Resources/AppIcon.icns` or `Resources/dmg-background.tiff`. `./build.sh dist` asks Finder to arrange the installer window, so the first run asks permission for your terminal to control Finder.

## How it's built

The app is written in Swift and AppKit and talks to libVLC 3 through its C API. There's no Xcode project; `build.sh` compiles with `swiftc`.

| File | What it does |
|---|---|
| `Sources/Player.swift` | One libVLC player with its playlist, repeat, random, and A-B loop. Blocking libVLC calls run off the main thread. |
| `Sources/VideoView.swift` | Zoom and pan, done by cropping the source picture in VLC. |
| `Sources/TileView.swift`, `PlaylistView.swift` | Per-tile controls, the playlist, and the A-B popover. |
| `Sources/TileEdit.swift` | Closing and merging tiles in a running grid, and working out the new pattern. |
| `Sources/LayoutTree.swift` | Turns a pattern like `XOO/XOO` into nested splits so each dividing line drags on its own. |
| `Sources/GridWindowController.swift` | The grid, its draggable lines, the sidebar, and the window-wide keys. |
| `Sources/FileBrowserView.swift` | The file browser sidebar, its names/thumbnails views, and its Play on Screen menu. |
| `Sources/Thumbnails.swift` | Video thumbnails: Quick Look first, then a frame grabbed by libVLC, cached on disk. |
| `Sources/Settings.swift` | The preferences and the Settings window. |
| `Sources/Speakers.swift` | Choosing the speakers, and following them as they're connected and disconnected. |
| `Sources/Stats.swift` | The opt-in play statistics. |
| `Sources/Session.swift` | Saving and resuming windows and playlists, named sessions, and finding (or reconnecting) the file browser's starting folder. |
| `Sources/LayoutPicker.swift`, `Support.swift` | The layout picker and pattern parsing. |
| `Sources/DebugHarness.swift` | Test-only (`DEBUG=1 ./build.sh`): drives the app and saves pictures of the window. |

## Credits

Made by Kevin Dimond. And built with ❤️ from Claude Code.

Playback is by [libVLC](https://www.videolan.org/vlc/libvlc.html) from VideoLAN. libVLC and its plugins are licensed under the LGPL/GPL, and their source code is available at [videolan.org](https://www.videolan.org).

## License

Video Grid is free software, licensed under the [GNU General Public License v3.0 or later](LICENSE). You can use, share and change it, as long as versions you share stay under the same license.
