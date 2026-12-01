import Foundation

/// Changing a running grid's layout: closing a tile or merging tiles. The result is a new
/// `GridLayout` plus, for each of its tiles, which old tile (and so which player) goes there.
enum TileEdit {
    struct Result {
        let layout: GridLayout
        /// `survivors[i]` is the old index of the tile that becomes tile i, or `newTile` for an
        /// added, empty tile.
        let survivors: [Int]
    }

    static let newTile = -1

    /// Where an added tile goes, next to the tile it splits.
    enum Side: CaseIterable {
        case left, right, above, below
        var title: String {
            switch self {
            case .left: return "Left"
            case .right: return "Right"
            case .above: return "Above"
            case .below: return "Below"
            }
        }
    }

    /// Adds an empty tile by cutting tile `index` in two: the new tile takes the half on `side`.
    /// Nil when the grid would get too big.
    static func split(_ index: Int, side: Side, in layout: GridLayout) -> Result? {
        guard layout.tiles.indices.contains(index) else { return nil }
        let beside = side == .left || side == .right
        // Double the grid along the cut, so every span is even and the tile halves exactly.
        // `make` shrinks the grid back wherever it can.
        let sr = beside ? 1 : 2, sc = beside ? 2 : 1
        var cells: [(old: Int, spec: TileSpec)] = layout.tiles.enumerated().map { i, t in
            (i, TileSpec(row: t.row * sr, col: t.col * sc, rowSpan: t.rowSpan * sr, colSpan: t.colSpan * sc))
        }
        let t = cells[index].spec
        let first: TileSpec, second: TileSpec       // left/top half, right/bottom half
        if beside {
            let h = t.colSpan / 2
            first = TileSpec(row: t.row, col: t.col, rowSpan: t.rowSpan, colSpan: h)
            second = TileSpec(row: t.row, col: t.col + h, rowSpan: t.rowSpan, colSpan: t.colSpan - h)
        } else {
            let h = t.rowSpan / 2
            first = TileSpec(row: t.row, col: t.col, rowSpan: h, colSpan: t.colSpan)
            second = TileSpec(row: t.row + h, col: t.col, rowSpan: t.rowSpan - h, colSpan: t.colSpan)
        }
        let newGoesSecond = side == .right || side == .below
        cells[index].spec = newGoesSecond ? first : second
        cells.append((newTile, newGoesSecond ? second : first))
        return make(rows: layout.rows * sr, cols: layout.cols * sc, cells)
    }

    /// How a closed tile's space is filled (Settings → Tiles).
    enum CloseMode: String { case share, neighbour }

    /// Closes tile `index`. `.share`: the other tiles in its row (or column) share its space.
    /// `.neighbour`: one tile next to it grows into it. Falls back to the other way when the first
    /// can't be done; nil when neither can (or it's the last tile).
    static func close(_ index: Int, in layout: GridLayout, mode: CloseMode) -> Result? {
        guard layout.tiles.count > 1, layout.tiles.indices.contains(index) else { return nil }
        let order: [CloseMode] = mode == .share ? [.share, .neighbour] : [.neighbour, .share]
        for m in order {
            if let r = (m == .share ? closeSharing(index, layout) : closeIntoNeighbour(index, layout)) { return r }
        }
        return nil
    }

    /// Tile `keep` grows to cover the rectangle around it and tile `other`; every tile inside that
    /// rectangle closes. Nil when the rectangle would cut through another tile.
    static func merge(_ keep: Int, with other: Int, in layout: GridLayout) -> Result? {
        guard keep != other, layout.tiles.indices.contains(keep), layout.tiles.indices.contains(other) else { return nil }
        let a = layout.tiles[keep], b = layout.tiles[other]
        let r0 = min(a.row, b.row), c0 = min(a.col, b.col)
        let r1 = max(a.row + a.rowSpan, b.row + b.rowSpan), c1 = max(a.col + a.colSpan, b.col + b.colSpan)
        let box = TileSpec(row: r0, col: c0, rowSpan: r1 - r0, colSpan: c1 - c0)
        var cells: [(old: Int, spec: TileSpec)] = []
        for (i, t) in layout.tiles.enumerated() where i != keep {
            if inside(t, box) { continue }                  // absorbed
            if overlaps(t, box) { return nil }              // the box would cut it in two
            cells.append((i, t))
        }
        cells.append((keep, box))
        return make(rows: layout.rows, cols: layout.cols, cells)
    }

    /// Tiles that `index` can merge with in one step: those sharing an edge with it, where the
    /// merged rectangle doesn't cut through anything else. With the side they're on.
    static func mergeCandidates(_ index: Int, in layout: GridLayout) -> [(index: Int, side: String)] {
        guard layout.tiles.indices.contains(index) else { return [] }
        let t = layout.tiles[index]
        var out: [(Int, String)] = []
        for (i, o) in layout.tiles.enumerated() where i != index {
            let side: String
            let rowsOverlap = o.row < t.row + t.rowSpan && t.row < o.row + o.rowSpan
            let colsOverlap = o.col < t.col + t.colSpan && t.col < o.col + o.colSpan
            if rowsOverlap && o.col + o.colSpan == t.col { side = "left" }
            else if rowsOverlap && o.col == t.col + t.colSpan { side = "right" }
            else if colsOverlap && o.row + o.rowSpan == t.row { side = "above" }
            else if colsOverlap && o.row == t.row + t.rowSpan { side = "below" }
            else { continue }
            if merge(index, with: i, in: layout) != nil { out.append((i, side)) }
        }
        return out
    }

    // MARK: Closing

    /// Removes the tile from the split it sits in, so its siblings share the space.
    private static func closeSharing(_ index: Int, _ layout: GridLayout) -> Result? {
        let tree = LayoutNode.build(layout)
        var rects: [(Int, FRect)] = []
        guard place(tree, FRect(x0: 0, y0: 0, x1: 1, y1: 1), removing: index, into: &rects) else { return nil }
        // Back to a grid: the smallest one whose lines fall on every tile edge.
        let cols = rects.reduce(1) { lcm($0, lcm($1.1.x0.d, $1.1.x1.d)) }
        let rows = rects.reduce(1) { lcm($0, lcm($1.1.y0.d, $1.1.y1.d)) }
        guard cols <= GridLayout.maxSide, rows <= GridLayout.maxSide else { return nil }
        let cells = rects.map { old, r in
            (old, TileSpec(row: r.y0.n * rows / r.y0.d, col: r.x0.n * cols / r.x0.d,
                           rowSpan: (r.y1 - r.y0).n * rows / (r.y1 - r.y0).d,
                           colSpan: (r.x1 - r.x0).n * cols / (r.x1 - r.x0).d))
        }
        return make(rows: rows, cols: cols, cells)
    }

    /// Lays out `node` in `rect` as if tile `removing` weren't there. False if it can't be left out
    /// (it sits in a fixed, unsplittable part of the layout).
    private static func place(_ node: LayoutNode, _ rect: FRect, removing: Int, into out: inout [(Int, FRect)]) -> Bool {
        switch node.kind {
        case .tile(let i):
            if i != removing { out.append((i, rect)) }
            return true
        case .split(let axis, let children):
            var kept: [(LayoutNode, Int)] = []
            for (child, w) in zip(children, node.initialWeights) {
                if case .tile(let i) = child.kind, i == removing { continue }
                kept.append((child, Int(w.rounded())))
            }
            let total = kept.reduce(0) { $0 + $1.1 }
            var acc = 0
            for (child, w) in kept {
                let a = Frac(acc, total), b = Frac(acc + w, total)
                acc += w
                let r = axis == .columns
                    ? FRect(x0: rect.x0 + (rect.x1 - rect.x0) * a, y0: rect.y0, x1: rect.x0 + (rect.x1 - rect.x0) * b, y1: rect.y1)
                    : FRect(x0: rect.x0, y0: rect.y0 + (rect.y1 - rect.y0) * a, x1: rect.x1, y1: rect.y0 + (rect.y1 - rect.y0) * b)
                if !place(child, r, removing: removing, into: &out) { return false }
            }
            return true
        case .fixedGrid(let items, let rows, let cols, let r0, let c0):
            if items.contains(where: { $0.index == removing }) { return false }
            let w = rect.x1 - rect.x0, h = rect.y1 - rect.y0
            for item in items {
                let s = item.spec
                out.append((item.index, FRect(
                    x0: rect.x0 + w * Frac(s.col - c0, cols), y0: rect.y0 + h * Frac(s.row - r0, rows),
                    x1: rect.x0 + w * Frac(s.col - c0 + s.colSpan, cols), y1: rect.y0 + h * Frac(s.row - r0 + s.rowSpan, rows))))
            }
            return true
        }
    }

    /// One tile next to it, with exactly the same edge, grows into its place.
    /// Tries left, right, above, below.
    private static func closeIntoNeighbour(_ index: Int, _ layout: GridLayout) -> Result? {
        let t = layout.tiles[index]
        let sides: [(TileSpec) -> Bool] = [
            { $0.row == t.row && $0.rowSpan == t.rowSpan && $0.col + $0.colSpan == t.col },
            { $0.row == t.row && $0.rowSpan == t.rowSpan && $0.col == t.col + t.colSpan },
            { $0.col == t.col && $0.colSpan == t.colSpan && $0.row + $0.rowSpan == t.row },
            { $0.col == t.col && $0.colSpan == t.colSpan && $0.row == t.row + t.rowSpan },
        ]
        for matches in sides {
            if let n = layout.tiles.indices.first(where: { $0 != index && matches(layout.tiles[$0]) }) {
                return merge(n, with: index, in: layout)
            }
        }
        return nil
    }

    // MARK: Building the new layout

    /// Turns tile rectangles (in grid cells) into a pattern, shrinking the grid where every line
    /// allows it, and works out which old tile ends up at each new position.
    static func make(rows: Int, cols: Int, _ cells: [(old: Int, spec: TileSpec)]) -> Result? {
        // Use the coarsest grid that still has a line at every tile edge.
        let gc = cells.reduce(cols) { gcd(gcd($0, $1.spec.col), $1.spec.colSpan) }
        let gr = cells.reduce(rows) { gcd(gcd($0, $1.spec.row), $1.spec.rowSpan) }
        let rows = rows / gr, cols = cols / gc
        var grid = Array(repeating: Array(repeating: Character("?"), count: cols), count: rows)
        // Any character but O, o and . names a big tile; each big tile needs its own.
        let letters = Array("ABCDEFGHIJKLMNPQRSTUVWXYZabcdefghijklmnpqrstuvwxyz0123456789")
        var next = 0
        for (_, s) in cells {
            let r = s.row / gr, c = s.col / gc, rs = s.rowSpan / gr, cs = s.colSpan / gc
            let ch: Character
            if rs == 1 && cs == 1 { ch = "O" } else {
                guard next < letters.count else { return nil }
                ch = letters[next]; next += 1
            }
            for rr in r..<(r + rs) { for cc in c..<(c + cs) {
                guard grid.indices.contains(rr), grid[rr].indices.contains(cc), grid[rr][cc] == "?" else { return nil }
                grid[rr][cc] = ch
            } }
        }
        guard !grid.joined().contains("?"),
              let layout = try? GridLayout.parse(grid.map { String($0) }.joined(separator: "/")) else { return nil }
        var survivors: [Int] = []
        for spec in layout.tiles {
            guard let cell = cells.first(where: {
                $0.spec.row / gr == spec.row && $0.spec.col / gc == spec.col
            }) else { return nil }
            survivors.append(cell.old)
        }
        return Result(layout: layout, survivors: survivors)
    }

    private static func inside(_ t: TileSpec, _ box: TileSpec) -> Bool {
        t.row >= box.row && t.col >= box.col
            && t.row + t.rowSpan <= box.row + box.rowSpan && t.col + t.colSpan <= box.col + box.colSpan
    }

    private static func overlaps(_ t: TileSpec, _ box: TileSpec) -> Bool {
        t.row < box.row + box.rowSpan && box.row < t.row + t.rowSpan
            && t.col < box.col + box.colSpan && box.col < t.col + t.colSpan
    }
}

// MARK: - Exact fractions (so a closed tile's space divides evenly)

private func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? abs(a) : gcd(b, a % b) }
private func lcm(_ a: Int, _ b: Int) -> Int { a / gcd(a, b) * b }

private struct Frac: Equatable {
    let n: Int, d: Int
    init(_ n: Int, _ d: Int) {
        let g = max(1, gcd(n, d)) * (d < 0 ? -1 : 1)
        self.n = n / g; self.d = d / g
    }
    static func + (a: Frac, b: Frac) -> Frac { Frac(a.n * b.d + b.n * a.d, a.d * b.d) }
    static func - (a: Frac, b: Frac) -> Frac { Frac(a.n * b.d - b.n * a.d, a.d * b.d) }
    static func * (a: Frac, b: Frac) -> Frac { Frac(a.n * b.n, a.d * b.d) }
}

private struct FRect {
    let x0: Frac, y0: Frac, x1: Frac, y1: Frac
    init(x0: Frac, y0: Frac, x1: Frac, y1: Frac) { self.x0 = x0; self.y0 = y0; self.x1 = x1; self.y1 = y1 }
    init(x0: Int, y0: Int, x1: Int, y1: Int) {
        self.init(x0: Frac(x0, 1), y0: Frac(y0, 1), x1: Frac(x1, 1), y1: Frac(y1, 1))
    }
}
