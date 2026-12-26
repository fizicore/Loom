import Foundation
import LoomGeometry

public struct LoomListStamps {
    private let lists: [(list: Element, stamp: UInt32)]
    private let generation: Int

    public init(_ runtime: LoomRuntime) {
        lists = runtime.lazyForEaches.map { ($0, $0.styleStamp) }
        generation = runtime.lazyListGeneration
    }

    public func differ(in runtime: LoomRuntime) -> Bool {
        runtime.lazyListGeneration != generation || lists.contains { $0.list.styleStamp != $0.stamp }
    }
}

public final class LoomLayoutSession {
    public let runtime: LoomRuntime
    public let engine: LayoutEngine
    public var keptElements: [Element] = []
    let headers: LoomHeaderPins
    public private(set) var rowGeneration = 0
    public private(set) var lastUpdate: TimeInterval = 0
    package var moveCurve: LoomCurve?
    public var onAnimatedUpdate: ((LoomAnimatedUpdate) -> Void)?
    public var onCarriedRows: ((_ scroll: Element, _ distance: CGPoint) -> Void)?
    public var flushed: ((_ result: UpdateResult, _ animation: Double) -> Void)?
    public var structuralAnimation: Double
    private var asked: LoomCurve?
    public private(set) var askedMotion: (duration: Double, curve: LoomCurve?) = (0, nil)
    public var nextCurve: LoomCurve?
    public var hostRules = LoomHostRules()
    public var willMoveRows: (([Element]) -> Void)?
    private var listMoves = LoomNotedListMoves()
    public weak var freeScroll: Element?
    public var followsLists = false
    public var listsChanged = false
    private let visibleRowsOnly: Bool
    private var margins: LoomRowMargins
    private lazy var appearances = runtime.document.hasAppearanceHandlers ? LoomAppearanceTracker() : nil
    private var layoutScale: CGFloat?
    private var hiddenPins: [LoomScrollPin] = []
    private var unpinned: Set<ObjectIdentifier> = []
    public private(set) var awaitsRows = false

    public init(document: Document, state: [String: Value] = [:], measurer: TextMeasurer,
                environment: LoomEnvironment? = nil, libraries: LoomLibraries? = nil,
                trust: LoomTrust = .untrusted, maximumElements: Int = LoomRuntimeLimits.elements, visibleRowsOnly: Bool = false,
                imageSizes: ((String) -> CGSize?)? = nil) {
        self.visibleRowsOnly = visibleRowsOnly
        margins = LoomRowMargins(document)
        structuralAnimation = document.meta["structuralAnimation"]?.asFiniteDouble ?? 0
        headers = LoomHeaderPins(document)
        runtime = LoomRuntime(document: document, environment: environment, initialState: state,
                              lazy: visibleRowsOnly, libraries: libraries ?? .standard, trust: trust, maximumElements: maximumElements,
                              spanTextLayout: measurer as? LoomSpanTextLayout, imageSizes: imageSizes)
        engine = LayoutEngine(measurer: measurer)
        engine.fractionalFrames = document.usesFractionalFrames
    }

    public func holdsRowContent(_ element: Element) -> Bool {
        guard hostRules.rigidRows, element.style.animation <= 0 else { return false }
        var isDeeper = false, isHeld = false
        for ancestor in sequence(first: element, next: \.parent).dropFirst() {
            if ancestor.isLazy { isHeld = isHeld || isDeeper }
            if !ancestor.kind.isTransparent { isDeeper = true }
        }
        return isHeld
    }

    public func holdsRowMotion(_ element: Element) -> Bool {
        guard holdsRowMotionForUpdate, element.style.animation <= 0 else { return false }
        return sequence(first: element, next: \.parent).dropFirst().contains { $0.isLazy }
    }

    public static var standardLazyMargin: CGFloat { LoomRowMargins.standard }

    private var holdsRowMotionForUpdate = false
    public var lazyMargin: CGFloat? {
        get { margins.list }
        set { margins.list = newValue }
    }

    public func runAppearanceHandlers() -> Bool {
        appearances?.update(runtime, engine: engine) ?? false
    }

    public func size(maxWidth: CGFloat) -> CGSize {
        prepareLayout()
        asked = nextCurve
        _ = update()
        while visibleRowsOnly, realizeFirstRows() { _ = update() }
        return engine.rootSize(runtime.root, in: CGSize(width: LoomChildDocumentPolicy.measurementWidth(maxWidth), height: .infinity))
    }

    private func realizeFirstRows() -> Bool {
        var changed = false
        for rows in runtime.lazyForEaches where rows.rowCount > 0 && rows.estimatedRowHeight == 0 && rows.realizedSpan == nil && !rows.isConcealed {
            if engine.holdsHiddenPages, rows.hiddenPage != nil { continue }
            if runtime.realize(rows, row: 0) != nil { changed = true }
        }
        return changed
    }

    private func prepareLayout() {
        if let layoutScale, layoutScale != engine.scale {
            runtime.root.invalidateSubtreeLayout()
        }
        layoutScale = engine.scale
    }

    public func insetTopLists(by inset: CGFloat, atTop: (Element) -> Bool) -> (list: Element?, changed: Bool) {
        var changed = Set<ObjectIdentifier>()
        func fit(_ e: Element, _ top: CGFloat) -> Element? {
            if e.style.hidden { return nil }
            if e.isPager {
                let pages = e.layoutChildren
                guard !pages.isEmpty else { return nil }
                let selected = pages[e.selectedPage]
                let list = fit(selected, top)
                for page in engine.pagesToShape(in: e) where page !== selected {
                    _ = fit(page, list == nil ? 0 : top)
                }
                return list
            }
            if e.kind == .scroll {
                guard atTop(e) else { return nil }
                if !e.hasStyleContentInsets, e.contentInsetTop != top {
                    e.contentInsetTop = top
                    e.invalidateLayout()
                    changed.insert(ObjectIdentifier(e))
                }
                return e
            }
            for child in e.children where e.hostsChosenAlternative(child) {
                if let list = fit(child, top) { return list }
            }
            return nil
        }
        let list = fit(runtime.root, inset)
        unpinned.formUnion(changed)
        return (list, !changed.isEmpty)
    }

    public func layout(in viewport: CGSize) -> Element {
        prepareLayout()
        let movesRows = nextCurve != nil
        (asked, nextCurve) = (nextCurve, nil)
        listMoves = LoomNotedListMoves()
        let shown = capturePins(in: viewport)
        let result = update(followsLists: followsLists)
        askedMotion = (result.animation, result.animationCurve)
        lastUpdate = LoomHostClock.now
        let kept: Set<ObjectIdentifier> = freeScroll.map { [ObjectIdentifier($0)] } ?? []
        freeScroll = nil
        let pins = takePins(shown)
        if result.needsLayout, asked != nil || structuralAnimation > 0 { (engine.leftPlaces, engine.rowsResized) = ([], false) }
        engine.layout(runtime.root, in: viewport)
        let rowsChanged = engine.rowsResized || result.changesChildren
        let anchors = pins.compactMap { pin -> LoomScrollPin? in
            var pin = pin
            return !kept.contains(ObjectIdentifier(pin.scroll)) && pin.restore(excluding: result.movedRows) ? pin : nil
        }
        if visibleRowsOnly {
            settleVisibleRows(in: viewport, holding: anchors, except: kept)
            for rows in runtime.lazyForEaches { rows.renderedRange = rows.isConcealed ? 0..<0 : RowWindow(rows, in: viewport)?.shownRows ?? 0..<0 }
        }
        if !announce(result, rowsChanged: rowsChanged, since: pins, movesRows: movesRows) {
            for anchor in anchors { carry(anchor.scroll, by: anchor.scroll.kind == .hscroll ? CGPoint(x: anchor.shift, y: 0) : CGPoint(x: 0, y: anchor.shift)) }
        }
        return runtime.root
    }

    private func carry(_ scroll: Element, by distance: CGPoint) {
        if distance != .zero { onCarriedRows?(scroll, distance) }
    }

    private func announce(_ result: UpdateResult, rowsChanged: Bool, since before: [LoomScrollPin], movesRows: Bool) -> Bool {
        var places = engine.leftPlaces ?? []
        let offsets = engine.leftOffsets
        (engine.leftPlaces, engine.leftOffsets) = (nil, [])
        let fades = hostRules.fadesOffscreenMoves ? listMoves.fades(in: runtime) : []
        let lifted = hostRules.moveBackdrop == nil ? [] : listMoves.rows(in: runtime)
        listMoves = LoomNotedListMoves()
        guard asked != nil || !places.isEmpty || !result.removed.isEmpty || !fades.isEmpty else { return false }
        let grows = places.contains { $0.element.kind == .textField && $0.element.frame.height != $0.frame.height }
        let change = LoomUpdateChange(result, isForced: false, rowsChanged: rowsChanged, fieldsChanged: grows, holdsStill: false, requested: asked?.duration, structuralDuration: structuralAnimation)
        guard change.duration > 0 else { return false }
        holdsRowMotionForUpdate = hostRules.suppressesRowMotion && !movesRows
        leaveOut(fades, of: &places)
        let scrolls = scrolls(leaving: offsets, since: before)
        for scroll in scrolls { carry(scroll.element, by: scroll.carried) }
        onAnimatedUpdate?(LoomAnimatedUpdate(curve: LoomUpdateChange.curve(asked, duration: change.duration), onlyMoves: asked == nil, places: places,
                                             scrolls: scrolls, fades: fades, lifted: lifted))
        moveCurve = LoomUpdateChange.curve(asked, duration: change.duration)
        return true
    }

    private func leaveOut(_ fades: [LoomListFade], of places: inout [(element: Element, frame: CGRect)]) {
        if !fades.isEmpty {
            let faded = Set(fades.flatMap { $0.leaving.map(\.element) + $0.coming }.map(ObjectIdentifier.init))
            places.removeAll { place in sequence(first: place.element, next: \.parent).contains { faded.contains(ObjectIdentifier($0)) } }
        }
        if hostRules.rigidRows { places.removeAll { holdsRowContent($0.element) } }
        places.removeAll { holdsRowMotion($0.element) }
    }

    private func scrolls(leaving offsets: [(element: Element, offset: CGPoint)], since before: [LoomScrollPin]) -> [(element: Element, carried: CGPoint, slid: CGPoint)] {
        var known = Set<ObjectIdentifier>()
        return offsets.compactMap { scroll, old in
            let by = CGPoint(x: scroll.scrollOffset.x - old.x, y: scroll.scrollOffset.y - old.y)
            guard known.insert(ObjectIdentifier(scroll)).inserted, by != .zero else { return nil }
            let held = scroll.kind == .hscroll ? by.y : before.first { $0.scroll === scroll }?.drift ?? (scroll.sticksToBottom ? 0 : by.y), slid = by.y - held
            return (scroll, CGPoint(x: by.x, y: held), CGPoint(x: 0, y: abs(slid) < 0.01 ? 0 : slid))
        }
    }

    public func realizeAllRows(containing kinds: Set<NodeKind>) {
        var visited = Set<ObjectIdentifier>()
        while true {
            let pending = runtime.lazyForEaches.filter { visited.insert(ObjectIdentifier($0)).inserted }
            guard !pending.isEmpty else { return }
            for rows in pending where template(rows, contains: kinds) {
                for index in 0..<rows.rowCount { runtime.realize(rows, row: index) }
                rows.orderRealizedRows()
            }
        }
    }

    private func template(_ rows: Element, contains kinds: Set<NodeKind>) -> Bool {
        let nodes = runtime.document.nodes
        var visited = Set<Int32>()
        func contains(_ index: Int32) -> Bool {
            guard visited.insert(index).inserted else { return false }
            let node = nodes[Int(index)]
            return kinds.contains(node.kind) || node.children.contains(where: contains)
        }
        return contains(rows.node)
    }

    @discardableResult
    private func update(followsLists: Bool = false) -> UpdateResult {
        let lists = followsLists ? LoomListStamps(runtime) : nil
        let result = flush()
        if lists?.differ(in: runtime) == true { listsChanged = true }
        if visibleRowsOnly, runtime.realizeRevealedRows() { flush() }
        return result
    }

    @discardableResult
    private func flush() -> UpdateResult {
        let result = runtime.flush()
        if hostRules.followsListMoves, !result.lazyRowMoves.isEmpty {
            let shown = listMoves.note(result.lazyRowMoves)
            if !shown.isEmpty { willMoveRows?(shown) }
        }
        if result.animation > asked?.duration ?? 0 { asked = LoomUpdateChange.curve(result.animationCurve, duration: result.animation) }
        flushed?(result, LoomUpdateChange(result, isForced: false, rowsChanged: result.changesChildren, fieldsChanged: false, holdsStill: false, requested: asked?.duration, structuralDuration: structuralAnimation).duration)
        return result
    }

    public func buildMoreRows() {
        for rows in runtime.lazyForEaches where rows.lazyState.openedAhead != nil && rows.realizedSpan != nil { rows.lazyState.openedAhead? += LoomRowMargins.step }
    }

    public func buildAllRows() {
        for rows in runtime.lazyForEaches where rows.lazyState.openedAhead != nil && rows.realizedSpan != nil { rows.lazyState.openedAhead = .infinity }
    }

    public func awaitsRows(in scroll: Element, _ viewport: CGSize) -> Bool {
        awaitsRows && runtime.lazyForEaches.contains { $0.lazyState.openedAhead != nil && RowWindow($0, in: viewport)?.scroll === scroll }
    }

    private func opensWithItsWindow(_ rows: Element, in viewport: CGSize) -> Bool {
        guard let window = RowWindow(rows, in: viewport), window.length.isFinite, let scroll = window.scroll, scroll.restsAtItsStart,
              !runtime.hasLoadMore || scroll.sticksToBottom else { return false }
        return !runtime.document.hasAppearanceHandlers || !runtime.document.handlesAppearance(under: rows.node)
    }

    private func settleVisibleRows(in viewport: CGSize, holding held: [LoomScrollPin], except kept: Set<ObjectIdentifier>) {
        engine.settlesRows = true
        defer { engine.settlesRows = false }
        awaitsRows = false
        guard !runtime.lazyForEaches.isEmpty else { return }
        if hostRules.buildsRowsAheadLater {
            for rows in runtime.lazyForEaches where rows.realizedSpan == nil {
                rows.lazyState.openedAhead = opensWithItsWindow(rows, in: viewport) ? 0 : nil
            }
        }
        let released = releaseDistantRows(in: viewport), fixed = kept.union(held.map { ObjectIdentifier($0.scroll) })
        var changed = released
        while realizeVisibleRows(in: viewport) || changed {
            changed = false
            rowGeneration &+= 1
            update()
            let pins = held + capturePins(in: viewport, limit: 1, except: fixed)
            engine.layout(runtime.root, in: viewport)
            for var pin in pins { _ = pin.restore() }
        }
        if released { runtime.pruneGeometryTargets() }
        runtime.endInsertions()
        for rows in runtime.lazyForEaches {
            rows.orderRealizedRows()
            guard rows.lazyState.openedAhead != nil, rows.realizedSpan != nil, !rows.isConcealed, !isHeld(rows) else { continue }
            if missesRowsAhead(rows, in: viewport) { awaitsRows = true } else { rows.lazyState.openedAhead = nil }
        }
    }

    private func missesRowsAhead(_ rows: Element, in viewport: CGSize) -> Bool {
        let ahead = margins.ahead(of: rows, atLeast: hostRules.rowPadding)
        guard let window = RowWindow(rows, in: viewport) else { return false }
        if missingPlannedRow(rows, in: window) != nil { return true }
        guard let opened = rows.lazyState.openedAhead, opened < ahead else { return false }
        let offsets = rows.rowOffsets, limit = window.top + window.length * (1 + ahead)
        let next = rows.firstUnrealizedLazyRow(from: window.firstBuiltRow(from: window.top - window.length * ahead), offsets: offsets, limit: limit, forward: true)
        return next < offsets.count && offsets[next] <= limit
    }

    private func missingPlannedRow(_ rows: Element, in window: RowWindow, from start: Int = 0, ahead: CGFloat = .infinity) -> Int? {
        guard let plan = rows.lazyState.plannedRows, plan.count == rows.rowCount, plan.rows.overlaps(window.shownRows) else { return nil }
        let offsets = rows.rowOffsets, reach = window.length * ahead
        return plan.rows.first { $0 >= start && !rows.isLazyRowRealized($0) && offsets[$0] >= window.top - reach && offsets[$0] <= window.top + window.length + reach }
    }

    private func planRows(_ rows: Element, in window: RowWindow, ahead margin: CGFloat) {
        let shown = window.shownRows
        if let plan = rows.lazyState.plannedRows, plan.rows.overlaps(shown) { return }
        let first = window.firstBuiltRow(from: window.top - window.length * margin)
        rows.lazyState.plannedRows = (first..<max(first, rows.rowOffsets.prefixEnd { $0 <= window.top + window.length * (1 + margin) }), rows.rowCount)
    }

    private func buildPlannedRows(_ rows: Element, in window: RowWindow, ahead: CGFloat) -> Bool {
        var changed = false, next = 0
        while let index = missingPlannedRow(rows, in: window, from: next, ahead: ahead), runtime.realize(rows, row: index) != nil {
            changed = true
            next = index + 1
        }
        return changed
    }

    private func realizeVisibleRows(in viewport: CGSize) -> Bool {
        var changed = false
        for rows in runtime.lazyForEaches where rows.rowCount > 0 && !rows.isConcealed && !isHeld(rows) {
            let window = RowWindow(rows, in: viewport), margin = margins.ahead(of: rows, atLeast: hostRules.rowPadding)
            let ahead = window.flatMap { window in rows.lazyState.openedAhead.map { min(margin, $0 + LoomRowMargins.edge / max(1, window.length)) } } ?? margin
            let offsets = window == nil ? [CGFloat](repeating: 0, count: rows.rowCount) : rows.rowOffsets
            let limit = window.map { $0.top + $0.length * (1 + ahead) } ?? 0
            let needsEstimate = window != nil && rows.estimatedRowHeight == 0 && rows.realizedSpan == nil
            if let window, !needsEstimate, let opened = rows.lazyState.openedAhead {
                if opened == 0 {
                    planRows(rows, in: window, ahead: margin)
                } else {
                    let built = buildPlannedRows(rows, in: window, ahead: opened < margin ? ahead : .infinity)
                    if opened >= margin { rows.lazyState.plannedRows = nil }
                    if built {
                        changed = true
                        continue
                    }
                }
            }
            var index = window.map { $0.firstBuiltRow(from: $0.top - $0.length * (needsEstimate ? margin : ahead)) } ?? 0
            while true {
                index = rows.firstUnrealizedLazyRow(from: index, offsets: offsets, limit: limit, forward: true)
                guard index < offsets.count, offsets[index] <= limit, runtime.realize(rows, row: index) != nil else { break }
                changed = true
                if needsEstimate { break }
                index += 1
            }
            if let header = headers.headerIndex(of: rows), !rows.isLazyRowRealized(header), runtime.realize(rows, row: header) != nil { changed = true }
        }
        return changed
    }

    private func isHeld(_ rows: Element) -> Bool { engine.holdsHiddenPages && rows.lazyState.isRegisteredLazyList && rows.hiddenPage != nil }

    private func releaseDistantRows(in viewport: CGSize) -> Bool {
        var changed = false
        for rows in runtime.lazyForEaches where !rows.isConcealed && !isHeld(rows) {
            guard let window = RowWindow(rows, in: viewport), let span = rows.realizedSpan else { continue }
            let (keep, slack) = keptViewports(of: rows)
            func bounds(_ viewports: CGFloat) -> (first: Int, end: Int) {
                let first = firstKeptRow(in: window, from: window.top - window.length * viewports)
                return (first, max(first, rows.rowOffsets.prefixEnd { $0 <= window.top + window.length * (1 + viewports) }))
            }
            let loose = bounds(keep + slack)
            guard span.lowerBound < loose.first || span.upperBound >= loose.end else { continue }
            let (first, end) = bounds(keep)
            let header = headers.headerIndex(of: rows)
            for index in LoomStaleRows(in: rows, keeping: first..<end)?.indices(in: rows, inUse: keptElements, isHeld: { $0 == header }) ?? [] {
                runtime.unrealize(rows, row: index)
                changed = true
            }
        }
        return changed
    }

    private func firstKeptRow(in window: RowWindow, from position: CGFloat) -> Int {
        hostRules.rowKeep != nil ? window.rows.row(before: position) : window.firstBuiltRow(from: position)
    }

    private func keptViewports(of rows: Element) -> (keep: CGFloat, slack: CGFloat) {
        let ahead = margins.ahead(of: rows, atLeast: hostRules.rowPadding)
        guard let asked = hostRules.rowKeep else { return (max(1.5, ahead + 1), 0) }
        return (max(ahead, max(0.25, rows.isLazyGrid ? min(asked, 1.5) : asked)), 0.5)
    }

    private func capturePins(in viewport: CGSize, limit: Int = LoomScrollPin.rowLimit, except kept: Set<ObjectIdentifier> = []) -> [LoomScrollPin] {
        defer { unpinned = [] }
        guard visibleRowsOnly else { return [] }
        var pins: [LoomScrollPin] = []
        let changes = limit == 1 || runtime.hasPendingChanges
        for rows in runtime.lazyForEaches where (changes || rows.layoutParent?.kind != .hlist) && LoomScrollPin.hasPlacedRows(rows) && !rows.isConcealed {
            guard let (scroll, top) = rows.listPlace, !kept.contains(ObjectIdentifier(scroll)), !unpinned.contains(ObjectIdentifier(scroll)), !hiddenPins.contains(where: { $0.scroll === scroll }),
                  let window = RowWindow(rows, in: viewport), window.length.isFinite else { continue }
            let index = pins.firstIndex { $0.scroll === scroll } ?? pins.count
            if index == pins.count { pins.append(LoomScrollPin(scroll, held: false)) }
            pins[index].pinRows(of: rows, top: top, shownOffset: scroll.scrollPosition - window.translation, settled: nil,
                                sticky: headers.pinnedHeader(of: rows)?.row, limit: limit, unmeasured: limit == 1)
        }
        for index in pins.indices { pins[index].sortRows() }
        return pins
    }

    private func takePins(_ shown: [LoomScrollPin]) -> [LoomScrollPin] {
        let pins = shown + hiddenPins
        func isHidden(_ pin: LoomScrollPin) -> Bool { pin.rows.first.map { isHeld($0.list) } == true }
        hiddenPins = pins.filter(isHidden)
        return pins.filter { !isHidden($0) }.map { $0.at($0.scroll.scrollPosition) }
    }
}

public extension Element {
    var textRuns: LoomParsedSpans {
        let s = style
        if s.markdown.isEmpty {
            switch s.spans {
            case .null: return LoomParsedSpans(plain: s.rawText)
            case let .spans(parsed): return parsed
            default: return LoomParsedSpans(LoomSpans.parse(s.spans))
            }
        }
        if s.spans.isNull && s.markdown == LoomRichMarkdown.mode {
            return LoomParsedSpans(LoomRichMarkdown.parse(s.rawText))
        }
        let spans = s.spans.isNull ? Value.spans(LoomParsedSpans(plain: s.rawText)) : s.spans
        return LoomParsedSpans(LoomSpans.parse(spans, markdown: s.markdown, boldInk: s.markdownInk,
                                               linkWeight: s.markdownLink))
    }
}

struct RowWindow {
    let rows: Element
    let scroll: Element?
    let horizontal: Bool
    let translation: CGFloat
    let top: CGFloat
    let length: CGFloat

    init?(_ rows: Element, in viewport: CGSize) {
        guard let list = rows.layoutParent, rows.rowCount > 0, rows.rowOffsets.count == rows.rowCount else { return nil }
        let horizontal = list.kind == .hlist
        let leading = list.style.logicalPadding.leading
        var origin = horizontal ? leading : list.style.padding.top
        var node = list
        var scroll: Element?
        var translation: CGFloat = 0
        var distorted = false
        while true {
            let style = node.style
            origin += horizontal ? node.frame.minX : node.frame.minY
            translation += horizontal ? style.offsetX : style.offsetY
            distorted = distorted || style.rotation != 0 || style.scale != 1 || style.scaleX != 1 || style.scaleY != 1 || style.flipsForRightToLeft
            guard let parent = node.layoutParent else { break }
            if parent.kind == (horizontal ? .hscroll : .scroll) {
                scroll = parent
                break
            }
            node = parent
        }
        let frame = scroll?.frame.size ?? viewport
        let offset = scroll?.scrollPosition ?? 0
        self.rows = rows
        self.scroll = scroll
        self.horizontal = horizontal
        self.translation = translation
        let mirroredExtent = horizontal && list.rightToLeft ? list.frame.width - 2 * leading : nil
        length = distorted ? .infinity : horizontal ? frame.width : frame.height
        if distorted { top = 0 } else if let mirroredExtent { top = mirroredExtent - offset + origin + translation - length } else { top = offset - origin - translation }
    }

    var shownRows: Range<Int> {
        let first = firstBuiltRow(from: top)
        return first..<max(first, rows.rowOffsets.prefixEnd { $0 < top + length })
    }

    func firstRow(from position: CGFloat) -> Int {
        let row = max(0, rows.rowOffsets.prefixEnd { $0 <= position } - 1)
        return rows.isLazyGrid ? rows.gridRowStart(row) : row
    }

    func firstBuiltRow(from position: CGFloat) -> Int { position >= rows.totalHeight && rows.totalHeight > 0 ? rows.rowCount : firstRow(from: position) }
}

extension Element {
    var isConcealed: Bool {
        var node: Element? = self
        while let current = node {
            if current.style.hidden { return true }
            node = current.parent
        }
        return isInactiveAlternative
    }
}

private extension Element {
    func orderRealizedRows() {
        let children = storedChildren
        guard children.count > 1 else { return }
        let table = lazyRows
        var previous = children[0].locals.last?.asInt ?? 0
        for i in 1..<children.count {
            if let table, previous >= 0, previous < table.count - 1, children[i] === table[previous + 1] {
                previous += 1
                continue
            }
            let current = children[i].locals.last?.asInt ?? 0
            if previous > current {
                revise()
                storedChildren = children.sorted { ($0.locals.last?.asInt ?? 0) < ($1.locals.last?.asInt ?? 0) }
                forgetLayoutChildren()
                return
            }
            previous = current
        }
    }
}
