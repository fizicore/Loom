import LoomGeometry

package struct LoomStaleRows {
    package let kept: Range<Int>
    private let span: ClosedRange<Int>

    package init?(in list: Element, offsets: [CGFloat], lower: CGFloat, upper: CGFloat) {
        guard let span = list.realizedSpan, span.upperBound < offsets.count else { return nil }
        if offsets[span.lowerBound] >= lower, offsets[span.upperBound] <= upper,
           (list.layoutParent?.style.spacing ?? 0) >= 0 { return nil }
        let first = list.row(before: lower)
        self.init(in: list, keeping: first..<max(first, offsets.prefixEnd { $0 <= upper }))
    }

    init?(in list: Element, keeping kept: Range<Int>) {
        guard let span = list.realizedSpan, list.lazyRows?.count == list.rowOffsets.count else { return nil }
        (self.span, self.kept) = (span, kept)
    }

    package func indices(in list: Element, limit: Int = .max, inUse: [Element]?, isHeld: (Int) -> Bool) -> [Int] {
        let rows = list.lazyRows ?? [], below = span.lowerBound..<max(span.lowerBound, min(kept.lowerBound, span.upperBound + 1))
        let above = max(kept.upperBound, span.lowerBound)..<max(kept.upperBound, span.lowerBound, span.upperBound + 1)
        let far = below.count + above.count > list.children.count * 4
            ? list.children.compactMap { $0.locals.last?.asInt }.filter { rows.indices.contains($0) && !kept.contains($0) } : Array(below) + above.reversed()
        let held = inUse.map { Set($0.flatMap { sequence(first: $0, next: \.parent).map(ObjectIdentifier.init) }) }
        var stale: [Int] = []
        for index in far where stale.count < limit {
            if let row = rows[index], !isHeld(index), held.map({ $0.contains(ObjectIdentifier(row)) || row.holdsScrolledContent }) != true { stale.append(index) }
        }
        return stale
    }
}

extension Element {
    package func row(before y: CGFloat) -> Int { gridRowStart(max(0, rowOffsets.prefixEnd { $0 < y } - 1)) }

    var holdsScrolledContent: Bool {
        var found = false
        forEachDescendant { found = found || $0.kind.isScroll && !$0.restsAtItsStart }
        return found
    }

    var restsAtItsStart: Bool {
        guard revealed.id == nil else { return false }
        if kind == .hscroll, rightToLeft { return scrollOffset.x >= contentSize.width - frame.width }
        return anchorsBottom ? sticksToBottom : scrollOffset == .zero
    }
}

extension LoomRuntime {
    @discardableResult
    package func realizeRevealedRows() -> Bool {
        var changed = false
        for rows in lazyForEaches where rows.layoutParentKind == .hlist && !rows.isConcealed {
            var node = rows.layoutParent?.layoutParent
            while let current = node, current.kind != .hscroll { node = current.layoutParent }
            if let id = node?.unrealisedRevealId, realizeRow(withId: id, in: rows) != nil { changed = true }
        }
        return changed
    }
}
