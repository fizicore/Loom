import LoomCompiler
@testable import LoomCore
@testable import LoomUI
import XCTest

final class LazyRowWindowTests: XCTestCase {
    private var runtime: LoomRuntime!

    private func list(_ source: String, without removed: [Int] = []) throws -> Element {
        runtime = LoomRuntime(document: try LoomCompiler.compile(source))
        let list = try XCTUnwrap(runtime.lazyForEaches.first)
        for index in 0..<list.rowCount { runtime.realize(list, row: index) }
        _ = runtime.flush()
        LayoutEngine(measurer: ZeroTextMeasurer()).layout(runtime.root, in: CGSize(width: 200, height: 200))
        for index in removed { runtime.unrealize(list, row: index) }
        return list
    }

    private func column(_ rows: Int = 100, spacing: Int = 0, without removed: [Int] = []) throws -> Element {
        try list("ScrollView { List(spacing: \(spacing)) { for n in range(\(rows)) key n { Rect().frame(width: 200, height: 20) } } }", without: removed)
    }

    private func window(_ lower: CGFloat, _ upper: CGFloat) -> LoomRowWindow {
        LoomRowWindow(top: lower, viewport: upper - lower, padding: 0)
    }

    private func stale(_ list: Element, _ lower: CGFloat, _ upper: CGFloat, pinned: Int = -1, retained: Int = -1, selected: Int? = nil, limit: Int = 100) -> [Int]? {
        LoomStaleRows(in: list, offsets: list.rowOffsets, lower: lower, upper: upper)?
            .indices(in: list, limit: limit, inUse: selected.map { [list.lazyRows?[$0]].compactMap { $0 } } ?? []) { $0 == pinned || $0 == retained }
    }

    func testTheSearchFindsTheSameRowAsAWalkFromTheTop() {
        let offsets: [CGFloat] = [0, 12, 12, 12, 30.5, 31, 80, 80, 200]
        for y in stride(from: CGFloat(-5), through: 210, by: 0.5) {
            let next = offsets.firstIndex { $0 >= y } ?? offsets.count
            XCTAssertEqual(LoomRowSearch.first(atOrAfter: y, in: offsets), next, "\(y)")
            XCTAssertEqual(LoomRowSearch.nearest(atOrAfter: y, in: offsets), min(next, 8), "\(y)")
            for rows in [0..<9, 2..<7, 4..<4] {
                XCTAssertEqual(LoomRowSearch.first(after: y, in: offsets, rows: rows, origin: 3), rows.first { offsets[$0] + 3 > y } ?? rows.upperBound, "\(y) \(rows)")
            }
        }
        XCTAssertNil(LoomRowSearch.nearest(atOrAfter: 4, in: []))
        XCTAssertEqual(LoomRowSearch.first(atOrAfter: 4, in: []), 0)
    }

    func testAWindowStartsOneRowEarlyAndAGridAtTheFirstCellOfItsRow() throws {
        let column = try column()
        XCTAssertEqual(column.row(before: 410), 20)
        XCTAssertEqual(column.row(before: 400), 19)
        XCTAssertEqual(column.row(before: -50), 0)
        let grid = try list("ScrollView { LazyGrid(columns: 4, spacing: 0) { for n in range(80) key n { Rect().frame(height: 20) } } }")
        XCTAssertEqual(LoomRowSearch.first(atOrAfter: 110, in: grid.rowOffsets), 24)
        XCTAssertEqual(grid.row(before: 110), 20)
    }

    func testAWindowGrowsWithEverythingTheListPassesOnItsWay() {
        var window = LoomRowWindow(top: 1000, viewport: 400, padding: 0.25)
        XCTAssertEqual([window.lower, window.upper], [900, 1500])
        window.cover(from: 1100, to: 1200, origin: 40)
        XCTAssertEqual([window.lower, window.upper], [900, 1560])
        window.cover(from: 300, to: 300, origin: 40, margin: 0.25)
        XCTAssertEqual([window.lower, window.upper], [160, 1560])
        window.cover(from: 1500, to: 1500, origin: 40, margin: 0.25)
        XCTAssertEqual([window.lower, window.upper], [160, 1960])
        let shifted = LoomRowWindow(top: 1000, visibleTop: 700, viewport: 400, padding: 1.5)
        XCTAssertEqual([shifted.lower, shifted.upper], [100, 2000])
    }

    func testRowsAreKeptFartherAwayThanTheyAreMade() {
        let window = LoomRowWindow(top: 1000, viewport: 400, padding: 0.25)
        XCTAssertTrue(window.kept(viewports: 4, slack: 0.5) == (-800, 3200))
        XCTAssertTrue(window.kept(viewports: 4, slack: 0) == (-600, 3000))
        XCTAssertTrue(LoomRowWindow(top: 1000, viewport: 400, padding: 0).kept(viewports: 0, slack: 0) == (900, 1500))
        var wide = window
        wide.cover(from: 0, to: 4000, origin: 0)
        XCTAssertTrue(wide.kept(viewports: 1, slack: 0) == (0, 4400))
    }

    func testMissingRowsAreFoundInOrderUntilThereAreTooMany() throws {
        let list = try column(without: [4, 5, 9, 14, 40]), offsets = list.rowOffsets
        XCTAssertEqual(window(100, 290).missing(in: list, offsets: offsets, limit: 4), [4, 5, 9, 14])
        XCTAssertEqual(window(100, 290).missing(in: list, offsets: offsets, limit: 3), nil)
        XCTAssertEqual(window(101, 279).missing(in: list, offsets: offsets, limit: 4), [5, 9])
        XCTAssertEqual(window(101, 280).missing(in: list, offsets: offsets, limit: 4), [5, 9, 14])
        XCTAssertEqual(window(301, 700).missing(in: list, offsets: offsets, limit: 0), [])
        var row = 6
        XCTAssertTrue(window(0, 500).findMissing(&row, in: list, offsets: offsets))
        XCTAssertEqual(row, 9)
        row = 15
        XCTAssertFalse(window(0, 500).findMissing(&row, in: list, offsets: offsets))
        XCTAssertEqual(row, 26)
        row = 30
        XCTAssertFalse(window(0, 500).findMissing(&row, in: list, offsets: offsets))
        XCTAssertEqual(row, 30)
    }

    func testAWindowKnowsWhetherItMissesARowBelowOrAbove() throws {
        let list = try column(without: [10, 50]), offsets = list.rowOffsets
        XCTAssertTrue(window(0, 1000).misses(below: 30, above: 29, in: list, offsets: offsets))
        XCTAssertTrue(window(200, 900).misses(below: 30, above: 29, in: list, offsets: offsets))
        XCTAssertFalse(window(201, 999).misses(below: 30, above: 29, in: list, offsets: offsets))
        XCTAssertFalse(window(0, 999).misses(below: 30, above: 9, in: list, offsets: offsets))
        XCTAssertFalse(window(0, 5000).misses(below: 100, above: -1, in: list, offsets: offsets))
    }

    func testRowsAreMadeInTurnBelowAndAboveTheScreen() throws {
        let list = try column(without: Array(0..<20) + Array(30..<100)), offsets = list.rowOffsets
        func order(from below: Int, _ above: Int, _ lower: CGFloat, _ upper: CGFloat) -> [Int] {
            var spread = LoomRowSpread(below: below, above: above), rows: [Int] = []
            while let (row, isBelow) = spread.next(in: list, offsets: offsets, within: window(lower, upper)) {
                XCTAssertEqual(isBelow, row >= below)
                rows.append(row)
            }
            return rows
        }
        XCTAssertEqual(order(from: 30, 19, 340, 680), [30, 19, 31, 18, 32, 17, 33, 34])
        XCTAssertEqual(order(from: 28, 21, 340, 680), [30, 19, 31, 18, 32, 17, 33, 34])
        XCTAssertEqual(order(from: 27, 19, 340, 620), [19, 18, 17, 30, 31])
        XCTAssertEqual(order(from: 100, 2, -500, 9000), [2, 1, 0])
        XCTAssertEqual(order(from: 98, -1, -500, 9000), [98, 99])
        XCTAssertEqual(order(from: 30, 19, 390, 590), [])
    }

    func testRowsOutsideTheKeptRangeAreGivenBackFromTheFarEnds() throws {
        let list = try column(without: Array(0..<20) + Array(60..<100))
        XCTAssertNil(stale(list, 400, 1180))
        XCTAssertEqual(stale(list, 500, 1000), [20, 21, 22, 23, 59, 58, 57, 56, 55, 54, 53, 52, 51])
        XCTAssertEqual(stale(list, 500, 1000, limit: 6), [20, 21, 22, 23, 59, 58])
        XCTAssertEqual(stale(list, 500, 1000, limit: 2), [20, 21])
        XCTAssertEqual(stale(list, 500, 1000, pinned: 20, retained: 22, selected: 58), [21, 23, 59, 57, 56, 55, 54, 53, 52, 51])
        XCTAssertEqual(stale(list, 2000, 3000), Array(20..<60))
        XCTAssertEqual(stale(list, 0, 100), Array((20..<60).reversed()))
    }

    func testAFewScatteredRowsAreGivenBackWithoutAWalkOverTheGap() throws {
        let list = try column(200, without: Array(1..<120) + Array(122..<200))
        XCTAssertEqual(list.children.count, 3)
        XCTAssertEqual(stale(list, 2400, 2420), [0])
        XCTAssertEqual(stale(list, 0, 10), [120, 121])
        XCTAssertEqual(stale(list, 0, 10, pinned: 120), [121])
        XCTAssertEqual(stale(list, 0, 10, limit: 1), [120])
        XCTAssertEqual(stale(list, 0, 10, retained: 120, selected: 121), [])
    }

    func testOverlappingRowsAreAlwaysLookedAt() throws {
        let list = try column(30, spacing: -5)
        XCTAssertEqual(stale(list, -100, 5000), [])
        XCTAssertNil(stale(try column(30, spacing: 5), -100, 5000))
    }

    func testAListMayMoveUntilTheFirstOrTheLastRowOnScreenChanges() {
        let offsets: [CGFloat] = [0, 30, 50, 90, 140, 200, 230, 300]
        func rows(_ y: CGFloat) -> [Int] { [y, y + 100].map { edge in offsets.lastIndex { 10 + $0 <= edge } ?? -1 } }
        for y in stride(from: CGFloat(10.5), to: 210, by: 0.5) {
            guard let steady = LoomRowSearch.steadyOffsets(at: y, height: 100, origin: 10, offsets: offsets, realized: 0...7) else {
                XCTFail("\(y)")
                continue
            }
            XCTAssertTrue(steady.contains(y), "\(y)")
            XCTAssertEqual(rows(steady.lowerBound), rows(y), "\(y)")
            XCTAssertEqual(rows(steady.upperBound - 0.25), rows(y), "\(y)")
            XCTAssertNotEqual(rows(steady.upperBound), rows(y), "\(y)")
            XCTAssertNotEqual(rows(steady.lowerBound - 0.25), rows(y), "\(y)")
        }
        XCTAssertNil(LoomRowSearch.steadyOffsets(at: 10, height: 100, origin: 10, offsets: offsets, realized: 0...7))
        XCTAssertNil(LoomRowSearch.steadyOffsets(at: 210, height: 100, origin: 10, offsets: offsets, realized: 0...7))
        XCTAssertNil(LoomRowSearch.steadyOffsets(at: 216, height: 95, origin: 10, offsets: offsets, realized: 0...7))
        XCTAssertNil(LoomRowSearch.steadyOffsets(at: 60, height: 100, origin: 10, offsets: offsets, realized: 2...7))
        XCTAssertNil(LoomRowSearch.steadyOffsets(at: 60, height: 100, origin: 10, offsets: offsets, realized: 0...8))
        XCTAssertEqual(LoomRowSearch.steadyOffsets(at: 45, height: 100, origin: 0, offsets: [0, 45, 45, 145, 145, 400], realized: 0...5), 45..<145)
    }

    func testTheFirstRowOnScreenIsTheOneThatHoldsTheScrollPosition() throws {
        let list = try list("ScrollView { List(spacing: 0) { for n in range(40) key n { Rect().frame(width: 200, height: n % 5 == 0 ? 0 : 20) } } }", without: [12])
        func shown(_ y: CGFloat, skipping skipped: Int = -1) -> Value? {
            LoomRowSearch.firstShown(in: list, from: y, height: 200) { row in
                let index = row.locals.last?.asInt ?? -1
                return index == skipped ? nil : .int(index)
            }?.key
        }
        XCTAssertEqual(shown(0), .int(1))
        XCTAssertEqual(LoomRowSearch.firstShown(in: list, from: 47, height: 200) { _ in .null }?.offset, 40)
        XCTAssertEqual(shown(59), .int(3))
        XCTAssertEqual(shown(59.5), .int(4))
        XCTAssertEqual(shown(80), .int(6))
        XCTAssertEqual(shown(47, skipping: 3), .int(4))
        XCTAssertEqual(shown(190), .int(13))
        XCTAssertNil(shown(-300))
        XCTAssertNil(shown(9000))
        let spaced = try self.list("ScrollView { List(spacing: 10) { for n in range(9) key n { Rect().frame(width: 200, height: n % 2 == 0 ? 20 : 0) } } }")
        XCTAssertEqual(LoomRowSearch.firstShown(in: spaced, from: 19.8, height: 200) { $0.locals.last }?.offset, 40, "a row without a height is not on screen")
    }

    func testClampedPrefetchWindowStaysInsideKeptWindow() {
        let needed = LoomRowWindow(top: 2000, viewport: 1000, padding: 0.25)
        var ahead = LoomRowWindow(top: 2000, visibleTop: 1400, viewport: 1000, padding: 1.5)
        ahead.cover(from: 2000, to: 4200, origin: 0, margin: 0.25)
        let keep = needed.kept(viewports: 1.5, slack: 0)
        ahead.clamp(lower: keep.lower, upper: keep.upper)
        XCTAssertGreaterThanOrEqual(ahead.lower, keep.lower)
        XCTAssertLessThanOrEqual(ahead.upper, keep.upper)
        XCTAssertLessThanOrEqual(ahead.lower, needed.lower)
        XCTAssertGreaterThanOrEqual(ahead.upper, needed.upper)
    }
}
