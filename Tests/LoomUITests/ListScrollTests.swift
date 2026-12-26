import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class ListScrollTests: XCTestCase {
    static let source = """
    state items = []
    ScrollView {
        VStack(spacing: 0) {
            Rect().fill("#cc3366").frame(height: 30).fillWidth()
            List(spacing: SPACING) {
                for item in items key item.id {
                    if item.h > 0 {
                        Rect().fill(item.c).frame(height: item.h).fillWidth()
                    }
                }
            }
        }
    }
    """

    func value(_ heights: [(Int, Double)]) -> Value {
        .list(heights.map { .record(["id": .int($0.0), "c": .string($0.0 % 2 == 0 ? "#3366cc" : "#66cc33"), "h": .double($0.1)]) })
    }

    func make(_ rows: [(Int, Double)], spacing: Int) throws -> (LoomView, NSWindow) {
        let source = ListScrollTests.source.replacingOccurrences(of: "SPACING", with: String(spacing))
        let view = try loomView(source, width: 400, height: 600, encoded: true)
        let window = makeWindow(view, style: [.titled])
        view.runtime.set("items", value(rows))
        view.updateNow()
        return (view, window)
    }

    func rowLayers(_ view: LoomView) -> [Int: CGRect] {
        guard let fe = view.runtime.lazyForEaches.first else { return [:] }
        var out: [Int: CGRect] = [:]
        for row in fe.children {
            guard let i = row.locals.last?.asInt else { continue }
            for c in row.layoutChildren {
                if let l = c.renderObject as? CALayer, l.superlayer != nil { out[i] = l.frame }
            }
        }
        return out
    }

    func checkPlacement(_ view: LoomView, spacing: CGFloat, _ context: String) {
        guard let fe = view.runtime.lazyForEaches.first else { return XCTFail("no lazy list") }
        let n = fe.rowCount
        var lo = Int.max, hi = -1
        for row in fe.children {
            guard let i = row.locals.last?.asInt else { continue }
            lo = min(lo, i)
            hi = max(hi, i)
            for c in row.layoutChildren {
                XCTAssertEqual(c.frame.minY, fe.rowOffsets[i], accuracy: 0.01, "\(context): row \(i) placed at its offset")
                XCTAssertEqual(c.frame.height, fe.rowHeights[i], accuracy: 0.01, "\(context): row \(i) height")
            }
        }
        let span = fe.realizedSpan
        XCTAssertEqual(span?.lowerBound ?? Int.max, lo, "\(context): realised span low")
        XCTAssertEqual(span?.upperBound ?? -1, hi, "\(context): realised span high")
        var y: CGFloat = 0
        for i in 0..<n {
            if abs(fe.rowOffsets[i] - y) > 0.01 { return XCTFail("\(context): offset \(i) is \(fe.rowOffsets[i]), expected \(y)") }
            let h = fe.rowHeights[i]
            let realised = fe.lazyRows?[i] != nil
            y += (h.bitPattern != 0 || realised ? h : fe.rowHeightEstimate) + (i + 1 < n ? spacing : 0)
        }
    }

    func testScrollWithinVisibleRowsKeepsTheirLayersUntilTheNextBoundary() throws {
        let rows = (0..<100).map { ($0, 44.0) }
        let (view, window) = try make(rows, spacing: 0)
        defer { window.close() }
        let scroll = try XCTUnwrap(view.firstScroll())
        let layer = try XCTUnwrap(scroll.renderObject as? ScrollLayer)
        view.coalescesListScrollUpdates = true
        view.scroll(scroll, by: 77)
        let renders = view.renderer.renders
        let layers = rowLayers(view)
        view.scroll(scroll, by: 1)
        XCTAssertEqual(view.renderer.renders, renders)
        XCTAssertEqual(rowLayers(view), layers)
        XCTAssertEqual(layer.content.position.y, -78, accuracy: 0.01)
        view.scroll(scroll, by: 50)
        XCTAssertGreaterThan(view.renderer.renders, renders)
        XCTAssertEqual(layer.content.position.y, -128, accuracy: 0.01)
        checkPlacement(view, spacing: 0, "after crossing the next row boundary")
    }

    func testARowInUseStaysWhenItsListScrollsAway() throws {
        for row in ["ScrollView(.horizontal) { HStack { Rect().frame(width: 2000, height: 40) } }", "ScrollView { Rect().frame(height: 2000) }", "TextField(\"\", text: $typed).id(str(r))"] {
            let view = try rendered("state typed = \"\"\nScrollView { List(spacing: 0) { for r in range(2000) key r { \(row).frame(height: 40) } } }", width: 300, height: 400), window = makeWindow(view, style: [.titled])
            defer { window.close() }
            let list = try XCTUnwrap(view.firstScroll()), rows = try XCTUnwrap(view.runtime.lazyForEaches.first)
            func scroll(to offset: CGFloat) {
                view.scroll(list, by: offset - list.scrollOffset.y)
                let deadline = Date().addingTimeInterval(5)
                while view.hasPendingPrefetch && Date() < deadline { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005)) }
            }
            scroll(to: 0)
            let used = try XCTUnwrap(rows.lazyRows?[2]), inner = used.children.first { $0.kind.isScroll }
            if let inner { inner.kind == .hscroll ? view.scroll(inner, byX: 700) : view.scroll(inner, by: 700) } else { XCTAssertTrue(view.focusField(id: "2")) }
            let typing = window.firstResponder
            for offset in [20_000, 0] as [CGFloat] {
                scroll(to: offset)
                XCTAssertTrue(rows.lazyRows?[2] === used, "\(row) \(offset)")
                XCTAssertEqual(inner?.scrollPosition ?? 700, 700, "\(row) \(offset)")
                XCTAssertTrue(window.firstResponder === typing, "\(row) \(offset)")
                XCTAssertLessThan(rows.children.count, 80, "\(row) \(offset)")
            }
            if let inner { inner.scrollPosition = 0 } else { window.makeFirstResponder(nil) }
            scroll(to: 20_000)
            XCTAssertNil(rows.lazyRows?[2], row)
        }
    }

    func testRealizingRetiredInteriorRowRepairsItsLayer() throws {
        let (view, window) = try make((0..<100).map { ($0, 44) }, spacing: 0)
        defer { window.close() }
        let rows = try XCTUnwrap(view.runtime.lazyForEaches.first)
        let coverage = rows.createdRange
        XCTAssertGreaterThan(coverage.count, 4)
        let index = coverage.lowerBound + 2
        let original = try XCTUnwrap(rowLayers(view)[index])
        view.runtime.unrealize(rows, row: index)
        XCTAssertFalse(rows.createdRange.contains(index))
        XCTAssertTrue(rows.createdRange.contains(index + 1))
        let row = try XCTUnwrap(view.runtime.realize(rows, row: index))
        XCTAssertTrue(row.touched)
        view.updateNow()
        XCTAssertEqual(rowLayers(view)[index], original)
    }

    func testRealizedRowsRestartTheCreatedSpanFromTheCreateBand() throws {
        let (view, window) = try make((0..<200).map { ($0, 44) }, spacing: 0)
        defer { window.close() }
        let scroll = try XCTUnwrap(view.firstScroll())
        let rows = try XCTUnwrap(view.runtime.lazyForEaches.first)
        view.scroll(scroll, by: 1)
        rows.createdSpan = -10_000...10_000
        let next = rows.createdRange.upperBound + 20
        XCTAssertNotNil(view.runtime.realize(rows, row: next))
        view.scroll(scroll, by: 1)
        let span = try XCTUnwrap(rows.createdSpan)
        XCTAssertLessThanOrEqual(span.upperBound - span.lowerBound, scroll.frame.height + 2 * view.renderer.createMargin + 1)
    }

    func testLayerBackedListKeepsIndividualTextLayers() throws {
        let source = """
        ScrollView {
            List {
                for title in ["First", "Second"] key title {
                    VStack {
                        Text(title).id(title)
                    }.frame(height: 40).fillWidth().background("card")
                }
            }
        }
        """
        let document = try LoomCompiler.compile(source)
        let view = LoomView(document: document, frame: NSRect(x: 0, y: 0, width: 240, height: 100), rendersInitially: false)
        view.preferLayerBackedListRendering()
        view.updateNow()
        let title = try XCTUnwrap(view.element(id: "First")?.renderObject as? TextLayer)
        XCTAssertTrue(title.hasGlyphs)
    }

    private func drainPrefetch(_ view: LoomView, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(5)
        while view.hasPendingPrefetch && Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005))
        }
        XCTAssertFalse(view.hasPendingPrefetch, file: file, line: line)
    }

    func testSyncScrollingMatchesAFreshViewAtEveryStop() throws {
        var rng = SystemRandomNumberGenerator()
        for spacing in [0, 4] {
            var rows: [(Int, Double)] = (0..<600).map { ($0, [44, 44, 60, 30, 22, 90, 0][Int.random(in: 0..<7, using: &rng)]) }
            let (view, window) = try make(rows, spacing: spacing)
            defer { window.close() }
            guard let s = view.firstScroll() else { return XCTFail("no scroll") }
            var nextId = 10_000
            for round in 0..<30 {
                let steps = Int.random(in: 1...40, using: &rng)
                let step = CGFloat(Int.random(in: -40...60, using: &rng))
                for _ in 0..<steps { view.scroll(s, by: step) }
                if round % 3 == 0 { drainPrefetch(view) }
                if round % 5 == 4 {
                    let at = Int.random(in: 0..<rows.count, using: &rng)
                    if Bool.random(using: &rng) {
                        rows.insert((nextId, 50), at: at)
                        nextId += 1
                    } else {
                        rows.remove(at: at)
                    }
                    view.runtime.set("items", value(rows))
                    view.updateNow()
                }
                checkPlacement(view, spacing: CGFloat(spacing), "spacing \(spacing) round \(round)")
                let top = s.scrollOffset.y, bottom = top + 600
                let a = rowLayers(view)
                view.runtime.invalidateAllLayout()
                view.updateNow()
                XCTAssertEqual(s.scrollOffset.y, top, "spacing \(spacing) round \(round): offset kept by a full layout")
                let b = rowLayers(view)
                var compared = 0
                for (i, f) in b where f.maxY > top && f.minY < bottom {
                    XCTAssertEqual(a[i], f, "spacing \(spacing) round \(round): visible row \(i) layer")
                    compared += 1
                }
                XCTAssertGreaterThan(compared, 0, "spacing \(spacing) round \(round)")
            }
        }
    }

    func testReleasedEmptyRowsKeepZeroHeightInAFullLayout() throws {
        let rows: [(Int, Double)] = (0..<1500).map { ($0, $0 % 3 == 1 ? 0 : 44) }
        let (view, window) = try make(rows, spacing: 0)
        defer { window.close() }
        guard let fe = view.runtime.lazyForEaches.first, let s = view.firstScroll() else { return XCTFail("no list") }
        for _ in 0..<300 { view.scroll(s, by: 40) }
        drainPrefetch(view)
        XCTAssertNil(fe.lazyRows?[1], "the first empty row is released")
        let top = s.scrollOffset.y
        let before = rowLayers(view)
        let offsets = fe.rowOffsets
        view.runtime.invalidateAllLayout()
        view.updateNow()
        XCTAssertEqual(s.scrollOffset.y, top)
        XCTAssertEqual(fe.rowOffsets, offsets, "a full layout keeps every offset")
        XCTAssertEqual(rowLayers(view), before, "and every row layer")
        checkPlacement(view, spacing: 0, "after a full layout")
    }

    func testIdlePrefetchKeepsACreatedBufferWithFewRenders() throws {
        let (view, window) = try make((0..<3000).map { ($0, 44) }, spacing: 0)
        defer { window.close() }
        guard let fe = view.runtime.lazyForEaches.first, let s = view.firstScroll() else { return XCTFail("no list") }
        drainPrefetch(view)
        let renders0 = view.metrics.idleRenders, passes0 = view.metrics.idlePasses
        let buffer = view.renderer.keepMargin - view.renderer.prefetchSlack
        let steps = 400
        for step in 0..<steps {
            view.scroll(s, by: step < 300 ? 9 : -9)
            drainPrefetch(view)
            let top = s.scrollOffset.y
            for row in fe.children {
                guard let i = row.locals.last?.asInt else { continue }
                let y = fe.rowOffsets[i]
                guard y + 44 > top - buffer + 44, y < top + 600 + buffer - 44 else { continue }
                XCTAssertTrue(row.layoutChildren.allSatisfy { $0.renderObject != nil }, "step \(step): row \(i) at \(y) has layers ahead of the viewport at \(top)")
            }
            var i = 0
            while i < fe.rowCount && fe.rowOffsets[i] < top + 600 + buffer - 44 {
                if fe.rowOffsets[i] + 44 > top - buffer + 44 { XCTAssertNotNil(fe.lazyRows?[i], "step \(step): row \(i) realised") }
                i += 1
            }
        }
        let renders = view.metrics.idleRenders - renders0, passes = view.metrics.idlePasses - passes0
        XCTAssertLessThan(renders, steps / 8, "idle renders only when the created buffer runs low")
        XCTAssertLessThan(passes, steps / 4, "idle passes only when rows are needed or stale")
    }

    func testRealizedSpanFollowsRealizeAndUnrealize() throws {
        let (view, window) = try make((0..<2000).map { ($0, 44) }, spacing: 0)
        defer { window.close() }
        guard let fe = view.runtime.lazyForEaches.first, let s = view.firstScroll() else { return XCTFail("no list") }
        for _ in 0..<200 { view.scroll(s, by: 37) }
        drainPrefetch(view)
        let indices = fe.children.compactMap { $0.locals.last?.asInt }
        XCTAssertEqual(fe.realizedSpan, indices.min()!...indices.max()!)
        let keep = 600 * (1 + 2 * view.lazyKeep) / 44 + 8
        XCTAssertLessThanOrEqual(CGFloat(fe.children.count), keep, "stale rows are released while idle")
    }
}
