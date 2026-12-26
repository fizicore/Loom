import Foundation
import LoomGeometry
import LoomCore

enum LoomRowSearch {
    static func first(atOrAfter y: CGFloat, in offsets: [CGFloat]) -> Int {
        offsets.prefixEnd { $0 < y }
    }

    static func first(after y: CGFloat, in offsets: [CGFloat], rows: Range<Int>, origin: CGFloat = 0) -> Int {
        rows.prefixEnd { origin + offsets[$0] <= y }
    }

    static func nearest(atOrAfter y: CGFloat, in offsets: [CGFloat]) -> Int? {
        offsets.isEmpty ? nil : min(first(atOrAfter: y, in: offsets), offsets.count - 1)
    }

    static func firstShown(in list: Element, from y: CGFloat, height: CGFloat, key: (Element) -> Value?) -> (key: Value, offset: CGFloat)? {
        let offsets = list.rowOffsets
        guard let rows = list.lazyRows, offsets.count == rows.count else { return nil }
        let heights = list.rowHeightList
        var row = max(0, first(atOrAfter: y, in: offsets) - 1)
        while row < rows.count && offsets[row] < y + height {
            if let shown = rows[row], row < heights.count, heights[row] > 0.5, offsets[row] + heights[row] > y + 0.5, let key = key(shown) {
                return (key, offsets[row])
            }
            row += 1
        }
        return nil
    }

    static func steadyOffsets(at y: CGFloat, height: CGFloat, origin: CGFloat, offsets: [CGFloat], realized: ClosedRange<Int>) -> Range<CGFloat>? {
        let bottom = y + height
        guard offsets.indices.contains(realized.upperBound),
              y > origin + offsets[realized.lowerBound], bottom < origin + offsets[realized.upperBound] else { return nil }
        let rows = realized.lowerBound..<realized.upperBound
        let top = first(after: y, in: offsets, rows: rows, origin: origin)
        let end = first(after: bottom, in: offsets, rows: rows, origin: origin)
        let lower = max(origin + offsets[top - 1], origin + offsets[end - 1] - height)
        let upper = min(origin + offsets[top], origin + offsets[end] - height)
        return lower < upper ? lower..<upper : nil
    }
}

struct LoomRowWindow {
    private let top: CGFloat
    private let viewport: CGFloat
    private(set) var lower: CGFloat
    private(set) var upper: CGFloat

    init(top: CGFloat, viewport: CGFloat, padding: CGFloat) {
        self.init(top: top, visibleTop: top, viewport: viewport, padding: padding)
    }

    init(top: CGFloat, visibleTop: CGFloat, viewport: CGFloat, padding: CGFloat) {
        self.top = top
        self.viewport = viewport
        lower = min(top, visibleTop) - viewport * padding
        upper = max(top, visibleTop) + viewport * (1 + padding)
    }

    mutating func cover(from first: CGFloat, to last: CGFloat, origin: CGFloat, margin: CGFloat = 0) {
        lower = min(lower, first - origin - viewport * margin)
        upper = max(upper, last - origin + viewport * (1 + margin))
    }

    mutating func clamp(lower minLower: CGFloat, upper maxUpper: CGFloat) {
        lower = max(lower, minLower)
        upper = min(upper, maxUpper)
    }

    func kept(viewports: CGFloat, slack: CGFloat) -> (lower: CGFloat, upper: CGFloat) {
        (min(lower, top - viewport * max(0.25, viewports + slack)), max(upper, top + viewport * max(1.25, 1 + viewports + slack)))
    }

    func findMissing(_ row: inout Int, in list: Element, offsets: [CGFloat]) -> Bool {
        guard row < offsets.count, offsets[row] <= upper else { return false }
        row = list.firstUnrealizedLazyRow(from: row, offsets: offsets, limit: upper, forward: true)
        return row < offsets.count && offsets[row] <= upper
    }

    func missing(in list: Element, offsets: [CGFloat], limit: Int) -> [Int]? {
        var missing: [Int] = []
        var row = list.row(before: lower)
        while findMissing(&row, in: list, offsets: offsets) {
            missing.append(row)
            guard missing.count <= limit else { return nil }
            row += 1
        }
        return missing
    }

    func misses(below: Int, above: Int, in list: Element, offsets: [CGFloat]) -> Bool {
        let next = list.firstUnrealizedLazyRow(from: below, offsets: offsets, limit: upper, forward: true)
        if next < offsets.count, offsets[next] <= upper { return true }
        let previous = list.firstUnrealizedLazyRow(from: above, offsets: offsets, limit: lower, forward: false)
        return previous >= 0 && offsets[previous] >= lower
    }
}

struct LoomRowSpread {
    private var below: Int
    private var above: Int
    private var triesBelow = true

    init(below: Int, above: Int) {
        self.below = below
        self.above = above
    }

    mutating func next(in list: Element, offsets: [CGFloat], within window: LoomRowWindow) -> (row: Int, isBelow: Bool)? {
        while true {
            let hasBelow = below < offsets.count && offsets[below] <= window.upper
            let hasAbove = above >= 0 && offsets[above] >= window.lower
            guard hasBelow || hasAbove else { return nil }
            defer { triesBelow.toggle() }
            if triesBelow, hasBelow {
                below += 1
                if !list.isLazyRowRealized(below - 1) { return (below - 1, true) }
            } else if !triesBelow, hasAbove {
                above -= 1
                if !list.isLazyRowRealized(above + 1) { return (above + 1, false) }
            }
        }
    }
}
