#if LOOM_PORTABLE
@testable import LoomDesktop
@testable import LoomRenderer
import CLoomHost
import LoomCompiler
import LoomCore
import LoomNavigation
@_spi(LoomDesktop) import LoomUI
import XCTest

final class PresentedWindowsTests: XCTestCase {
    private final class Pane: LoomHostView, PlacedPane {
        var placed: () -> Void = {}
        func place(_ frame: CGRect, clip: CGRect, in window: UInt32) { placed() }
        func unplace() {}
        func takeFocus(step: Int32) {}
    }

    private final class Window: LoomPresentedWindow {
        var seen: [String] = []
        override func shownChanged(_ shown: Bool) { seen.append(shown ? "shown" : "hidden") }
        override func fullScreenChanged(_ full: Bool) { seen.append("full \(full)") }
        override func willClose() { seen.append("closing") }
    }

    private let main = Window(size: CGSize(width: 300, height: 200))
    private var asked: [(UInt32, Bool?)] = []
    private let turn = Desktop.turnFullScreen, retitle = Desktop.retitle, shield = Desktop.shield, signal = Desktop.signal, isWindowActive = Screen.isWindowActive
    private let presenter = PresentedWindows.shared

    override func setUpWithError() throws {
        DesktopStage.install(presenter: PresentedWindows.shared)
        prepareDesktopText()
        Desktop.retitle = { _ in }
        Desktop.turnFullScreen = { [weak self] in self?.asked.append((Desktop.window.id, $0)) }
        main.name = "Main"
        main.makeKeyAndOrderFront(nil)
        let stage = try DesktopStage(main, title: "Main")
        stage.show()
        presenter.start(with: stage)
        frame(300, 200, 1, 1)
    }

    override func tearDown() {
        presenter.end()
        for id in Desktop.windows.keys where id != 0 { Desktop.windows[id] = nil }
        Desktop.window = Desktop.main
        Desktop.endDocuments()
        Desktop.main.place = nil
        (Desktop.turnFullScreen, Desktop.retitle, Desktop.shield, Desktop.signal, Screen.isWindowActive, LoomPresentedWindow.presenter) = (turn, retitle, shield, signal, isWindowActive, nil)
    }

    private func window(_ source: String = #"Button("Add") { emit("add") }.id("add").frame(width: 100, height: 40)"#, onAdd: @escaping () -> Void = {}) throws -> Window {
        let window = Window(size: CGSize(width: 100, height: 40))
        let view = LoomView(document: try LoomCompiler.compile(source), context: LoomUIContext(theme: .light, localize: { $0 }), frame: window.root.bounds, trust: .app)
        view.onEmit = { _, _ in onAdd() }
        window.fill(with: view)
        return window
    }

    private func draw(_ host: HostWindow, _ width: Float = 100, _ height: Float = 40) { host.perform { frame(width, height, 1, 1) } }
    private func click(_ host: HostWindow) {
        host.perform { for kind: UInt32 in 0 ... 2 { mouse(kind, 50, 20, 0, 1, 0) } }
        draw(host)
    }

    func testAWindowOfTheAppOpensBesideTheMainOne() throws {
        var added = 0
        let window = try window { added += 1 }
        XCTAssertNil(presenter.host(of: window))
        window.makeKeyAndOrderFront(nil)
        let host = try XCTUnwrap(presenter.host(of: window))
        XCTAssertNotEqual(host.id, 0)
        XCTAssertTrue(Desktop.windows[host.id] === host)
        draw(host)
        click(host)
        XCTAssertEqual(added, 1)
        click(Desktop.main)
        XCTAssertEqual(added, 1)
        XCTAssertTrue(Desktop.window === Desktop.main)
    }

    func testAShownWindowOpensOnce() throws {
        let window = try window()
        window.orderFront(nil)
        let host = presenter.host(of: window), count = Desktop.windows.count
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        XCTAssertTrue(presenter.host(of: window) === host)
        XCTAssertEqual(Desktop.windows.count, count)
    }

    func testAHiddenWindowLeavesAndComesBack() throws {
        let window = try window()
        window.makeKeyAndOrderFront(nil)
        let first = try XCTUnwrap(presenter.host(of: window))
        draw(first)
        window.orderOut(nil)
        XCTAssertNil(presenter.host(of: window))
        XCTAssertNil(first.stage)
        window.makeKeyAndOrderFront(nil)
        let second = try XCTUnwrap(presenter.host(of: window))
        XCTAssertFalse(second === first)
        XCTAssertEqual(second.presented, window)
    }

    func testAWindowShownBeforeTheProgramRunsOpensWithIt() throws {
        let stage = try XCTUnwrap(Desktop.main.stage), window = try window()
        presenter.end()
        window.orderFront(nil)
        XCTAssertNil(presenter.host(of: window))
        presenter.start(with: stage)
        XCTAssertNotNil(presenter.host(of: window))
        XCTAssertEqual(Desktop.windows.count, 2)
    }

    func testTheUserClosesAWindowOnlyIfItAgrees() throws {
        let window = try window()
        window.makeKeyAndOrderFront(nil)
        let host = try XCTUnwrap(presenter.host(of: window))
        window.closeInterceptor = { true }
        XCTAssertFalse(presenter.allowsClosing(host))
        XCTAssertNotNil(presenter.host(of: window))
        window.closeInterceptor = nil
        XCTAssertTrue(presenter.allowsClosing(host))
        XCTAssertEqual(window.seen, ["shown", "closing", "hidden"])
        XCTAssertNil(presenter.host(of: window))
        XCTAssertTrue(presenter.allowsClosing(host))
        XCTAssertEqual(window.seen, ["shown", "closing", "hidden"])
    }

    func testAWindowThatAsksTheUserStaysUntilTheAnswer() throws {
        let window = try window()
        window.makeKeyAndOrderFront(nil)
        let host = try XCTUnwrap(presenter.host(of: window))
        window.closeInterceptor = { true }
        XCTAssertFalse(presenter.allowsClosing(host))
        XCTAssertFalse(presenter.allowsClosing(host))
        XCTAssertEqual(window.seen, ["shown"])
        window.closeInterceptor = nil
        window.close()
        XCTAssertEqual(window.seen, ["shown", "closing", "hidden"])
        XCTAssertNil(presenter.host(of: window))
        XCTAssertNil(host.stage)
        XCTAssertFalse(window.isKeyWindow)
    }

    func testANewTitleReachesTheOpenWindow() throws {
        var titles: [(UInt32, String)] = []
        let window = try window()
        window.title = "First"
        window.makeKeyAndOrderFront(nil)
        let host = try XCTUnwrap(presenter.host(of: window))
        Desktop.retitle = { titles.append((Desktop.window.id, $0)) }
        window.title = "Early"
        titles = []
        draw(host)
        XCTAssertEqual(titles.map(\.0), [host.id])
        XCTAssertEqual(titles.map(\.1), ["Early"])
        window.title = "Later"
        XCTAssertEqual(titles.map(\.0), [host.id, host.id])
        XCTAssertEqual(titles.last?.1, "Later")
    }

    func testAWindowThatTheSystemClosesHearsItOnce() throws {
        let window = try window()
        window.makeKeyAndOrderFront(nil)
        let host = try XCTUnwrap(presenter.host(of: window))
        closeBySystem(host)
        host.wasClosed?()
        XCTAssertEqual(window.seen, ["shown", "closing", "hidden"])
        XCTAssertFalse(window.isVisible)
        XCTAssertNil(presenter.host(of: window))
    }

    func testAWindowMayCloseItselfInItsOwnClick() throws {
        var shown: Window?
        let window = try window { shown?.close() }
        shown = window
        window.makeKeyAndOrderFront(nil)
        let host = try XCTUnwrap(presenter.host(of: window))
        draw(host)
        click(host)
        XCTAssertEqual(window.seen, ["shown", "closing", "hidden"])
        XCTAssertNil(host.stage)
        click(Desktop.main)
    }

    func testAClosedWindowIsReleased() throws {
        weak var released: Window?
        try {
            let window = try window()
            released = window
            window.makeKeyAndOrderFront(nil)
            draw(try XCTUnwrap(presenter.host(of: window)))
        }()
        XCTAssertNotNil(released)
        released?.close()
        Desktop.windows = Desktop.windows.filter { $0.key == 0 }
        XCTAssertNil(released)
    }

    func testAProtectedWindowIsProtectedAgainInItsNextFirstFrame() throws {
        let window = try window(), other = try self.window(), area = CGRect(x: 0, y: 0, width: 10, height: 10)
        func isShielded(_ window: Window) throws -> Bool {
            let host = try XCTUnwrap(presenter.host(of: window))
            draw(host)
            return try XCTUnwrap(host.screen).showsGuarded
        }
        XCTAssertFalse(window.setCaptureExclusion(area))
        other.makeKeyAndOrderFront(nil)
        for _ in 0 ..< 2 {
            window.makeKeyAndOrderFront(nil)
            XCTAssertTrue(try isShielded(window))
            XCTAssertFalse(try isShielded(other))
            window.orderOut(nil)
        }
        XCTAssertTrue(window.setCaptureExclusion(nil))
        window.makeKeyAndOrderFront(nil)
        XCTAssertFalse(try isShielded(window))
        window.setCaptureExclusion(area)
        XCTAssertTrue(try isShielded(window))
        window.setCaptureExclusion(nil)
        XCTAssertFalse(try isShielded(window))
    }

    private func shields() -> () -> [String] {
        var asked: [String] = []
        Desktop.shield = { asked.append("\(Desktop.window.id) \($0)") }
        return {
            defer { asked = [] }
            return asked
        }
    }

    func testAProtectionIsAskedForWithoutWaitingForAFrame() {
        let asked = shields()
        var signals = 0
        Desktop.signal = { signals += 1 }
        main.setCaptureExclusion(CGRect(x: 0, y: 0, width: 10, height: 10))
        XCTAssertEqual(asked(), ["0 true"])
        XCTAssertEqual(signals, 1)
    }

    func testAWindowThatIsNotOpenYetIsProtectedByItsFirstFrameAndNoOtherWindowIs() throws {
        let window = try window(), asked = shields()
        window.makeKeyAndOrderFront(nil)
        let host = try XCTUnwrap(presenter.host(of: window))
        window.setCaptureExclusion(CGRect(x: 0, y: 0, width: 10, height: 10))
        XCTAssertEqual(asked(), [])
        draw(host)
        XCTAssertEqual(asked(), ["\(host.id) true"])
        draw(Desktop.main, 300, 200)
        XCTAssertEqual(asked(), ["0 false"])
    }

    func testAProtectionIsLiftedOnlyByAFrameAndNotAfterALaterRequest() {
        let area = CGRect(x: 0, y: 0, width: 10, height: 10), asked = shields()
        for draws in [false, true] {
            main.setCaptureExclusion(area)
            XCTAssertEqual(asked(), ["0 true"])
            if draws { draw(Desktop.main, 300, 200) }
            main.setCaptureExclusion(nil)
            main.setCaptureExclusion(area)
            draw(Desktop.main, 300, 200)
            XCTAssertFalse(asked().contains("0 false"))
            main.setCaptureExclusion(nil)
            XCTAssertEqual(asked(), [])
            draw(Desktop.main, 300, 200)
            XCTAssertEqual(asked(), ["0 false"])
        }
    }

    func testAProtectionAskedForWhileAFrameIsDrawnHoldsAfterIt() {
        let pane = Pane(frame: CGRect(x: 0, y: 0, width: 50, height: 50)), asked = shields()
        pane.placed = { [main] in main.setCaptureExclusion(CGRect(x: 0, y: 0, width: 10, height: 10)) }
        main.root.addSubview(pane)
        draw(Desktop.main, 300, 200)
        XCTAssertEqual(asked(), ["0 true", "0 true"])
    }

    func testAWindowProtectedBeforeTheProgramRunsOpensProtected() throws {
        let stage = try XCTUnwrap(Desktop.main.stage), window = try window()
        presenter.end()
        window.setCaptureExclusion(CGRect(x: 0, y: 0, width: 10, height: 10))
        window.orderFront(nil)
        presenter.start(with: stage)
        let host = try XCTUnwrap(presenter.host(of: window))
        draw(host)
        XCTAssertTrue(try XCTUnwrap(host.screen).showsGuarded)
    }

    #if LOOM_CAPTURE
    func testAPictureKeepsTheMainWindowWhileAnotherIsAskedFor() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: file) }
        Desktop.followWindows()
        let window = try window()
        window.makeKeyAndOrderFront(nil)
        for _ in 0 ..< 2 {
            XCTAssertTrue(loom_host_capture(file.path, 300, 200, 1, { frame($0, $1, $2, $3) }, { _, _, _, _, _, _ in }, { _, _, _, _, _ in }, { _, _, _ in }, { _ in false }))
            XCTAssertTrue(Desktop.main.stage?.window === main)
        }
        XCTAssertEqual(main.seen, ["shown"])
    }
    #endif

    func testAWindowKeepsItsStateWhileItIsHidden() throws {
        var titles: [String] = []
        let window = try window(), field = LoomHostView(frame: .zero)
        Desktop.retitle = { titles.append($0) }
        window.makeKeyAndOrderFront(nil)
        weak var first = presenter.host(of: window)?.stage
        window.makeFirstResponder(field)
        window.orderOut(nil)
        XCTAssertNil(first)
        window.title = "Hidden"
        window.toggleFullScreen(nil)
        titles = []
        window.makeKeyAndOrderFront(nil)
        let host = try XCTUnwrap(presenter.host(of: window))
        draw(host)
        XCTAssertEqual(titles, ["Hidden"])
        host.moved(to: WindowPlace(frame: window.frame))
        XCTAssertTrue(window.isShownFullScreen)
        XCTAssertTrue(window.focusTarget === field)
        XCTAssertTrue(window.isKeyWindow)
    }

    func testTheMainWindowComesBackWhileAnotherIsOpen() throws {
        let window = try window()
        window.makeKeyAndOrderFront(nil)
        Desktop.main.ended()
        Desktop.main.wasClosed?()
        XCTAssertFalse(main.isVisible)
        main.makeKeyAndOrderFront(nil)
        let host = try XCTUnwrap(presenter.host(of: main))
        XCTAssertNotEqual(host.id, 0)
        draw(host, 300, 200)
        XCTAssertTrue(main.isKeyWindow)
        XCTAssertFalse(window.isKeyWindow)
    }

    func testPopUpsLeaveWithTheMainWindowAndWindowsStay() throws {
        let popup = try window(), document = try window()
        popup._canBecomeKey = false
        popup.orderFront(nil)
        document.makeKeyAndOrderFront(nil)
        Desktop.main.wasClosed?()
        XCTAssertEqual(main.seen, ["shown", "closing", "hidden"])
        XCTAssertNil(presenter.host(of: popup))
        XCTAssertFalse(popup.isVisible)
        XCTAssertNotNil(presenter.host(of: document))
    }

    private func popUp() throws -> Window {
        let popUp = try window()
        popUp._canBecomeKey = false
        popUp.orderFront(nil)
        presenter.settle()
        return popUp
    }

    private func hideMainWithoutAskingTheHost() {
        Desktop.windows[0] = nil
        main.orderOut(nil)
        Desktop.windows[0] = Desktop.main
    }

    private func closeBySystem(_ host: HostWindow) {
        if host !== Desktop.main { loom_host_close_window(host.id) }
        host.ended()
        host.wasClosed?()
    }

    func testAPopUpLeavesWithTheWindowItOpenedIn() throws {
        let document = try window(), first = try popUp()
        document.makeKeyAndOrderFront(nil)
        let second = try popUp()
        closeBySystem(Desktop.main)
        XCTAssertNil(presenter.host(of: first))
        XCTAssertNotNil(presenter.host(of: second))
        closeBySystem(try XCTUnwrap(presenter.host(of: document)))
        XCTAssertNil(presenter.host(of: second))
        XCTAssertEqual(second.seen, ["shown", "closing", "hidden"])
    }

    func testAPopUpThatStandsFreeStaysWhileAnyWindowIsOpen() throws {
        let document = try window(), film = try window()
        (film._canBecomeKey, film.standsFree) = (false, true)
        film.orderFront(nil)
        document.makeKeyAndOrderFront(nil)
        closeBySystem(Desktop.main)
        XCTAssertNotNil(presenter.host(of: film))
        closeBySystem(try XCTUnwrap(presenter.host(of: document)))
        XCTAssertNil(presenter.host(of: film))
        XCTAssertEqual(film.seen, ["shown", "closing", "hidden"])
    }

    func testAPopUpLeavesWhenItsWindowIsHiddenAndTakesTheKeysNoMore() throws {
        let document = try window()
        document.makeKeyAndOrderFront(nil)
        let popUp = try popUp()
        popUp._canBecomeKey = true
        popUp.makeKeyAndOrderFront(nil)
        document.orderOut(nil)
        presenter.settle()
        XCTAssertNil(presenter.host(of: popUp))
        XCTAssertFalse(popUp.isKeyWindow)
        XCTAssertNotNil(presenter.host(of: main))
    }

    func testAPopUpLeavesWithTheMainWindowThatCameBack() throws {
        let popUp = try popUp()
        hideMainWithoutAskingTheHost()
        main.makeKeyAndOrderFront(nil)
        presenter.settle()
        closeBySystem(Desktop.main)
        XCTAssertNotNil(presenter.host(of: popUp))
        closeBySystem(try XCTUnwrap(presenter.host(of: main)))
        XCTAssertNil(presenter.host(of: popUp))
    }

    func testAPopUpStaysWhileAPlainMainWindowIsOpen() throws {
        presenter.end()
        let plain = LoomViewWindow(size: CGSize(width: 300, height: 200)), stage = try DesktopStage(plain, title: "Main")
        stage.show()
        presenter.start(with: stage)
        draw(Desktop.main, 300, 200)
        let popUp = try popUp()
        XCTAssertNotNil(presenter.host(of: popUp))
        popUp._canBecomeKey = true
        popUp.makeKeyAndOrderFront(nil)
        draw(Desktop.main, 300, 200)
        XCTAssertTrue(popUp.isKeyWindow)
        XCTAssertFalse(plain.isKeyWindow)
        XCTAssertTrue(presenter.allowsClosing(Desktop.main))
        closeBySystem(Desktop.main)
        XCTAssertNil(presenter.host(of: popUp))
        XCTAssertEqual(popUp.seen.suffix(2), ["closing", "hidden"])
    }

    func testAPopUpDoesNotOpenAloneInTheTurnTheLastWindowLeaves() throws {
        hideMainWithoutAskingTheHost()
        let popUp = try popUp()
        XCTAssertNil(presenter.host(of: popUp))
        XCTAssertFalse(popUp.isVisible)
    }

    func testAPopUpThatTookTheKeysKeepsThemWhileItsWindowDraws() throws {
        Screen.isWindowActive = { Desktop.window === Desktop.main }
        draw(Desktop.main, 300, 200)
        let popUp = try popUp()
        popUp._canBecomeKey = true
        popUp.makeKeyAndOrderFront(nil)
        draw(Desktop.main, 300, 200)
        draw(try XCTUnwrap(presenter.host(of: popUp)))
        XCTAssertTrue(popUp.isKeyWindow)
        XCTAssertFalse(main.isKeyWindow)
        popUp.orderOut(nil)
        draw(Desktop.main, 300, 200)
        XCTAssertTrue(main.isKeyWindow)
        popUp.makeKeyAndOrderFront(nil)
        click(Desktop.main)
        XCTAssertTrue(main.isKeyWindow)
        XCTAssertFalse(popUp.isKeyWindow)
    }

    func testANewWindowDoesNotHearThatItLostTheKeys() throws {
        let window = try window()
        var heard: [Notification.Name] = []
        let tokens = [LoomViewWindow.didBecomeKeyNotification, LoomViewWindow.didResignKeyNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: nil) { _ in heard.append(name) }
        }
        defer { tokens.forEach(NotificationCenter.default.removeObserver) }
        window.makeKeyAndOrderFront(nil)
        XCTAssertEqual(heard, [])
        XCTAssertTrue(window.isKeyWindow)
        window.orderOut(nil)
        window.makeKeyAndOrderFront(nil)
        XCTAssertEqual(heard, [LoomViewWindow.didResignKeyNotification, LoomViewWindow.didBecomeKeyNotification])
    }

    func testOneWindowHasTheKeys() throws {
        let window = try window(), popup = try self.window()
        popup._canBecomeKey = false
        window.makeKeyAndOrderFront(nil)
        XCTAssertTrue(window.isKeyWindow)
        XCTAssertFalse(main.isKeyWindow)
        popup.makeKeyAndOrderFront(nil)
        XCTAssertFalse(popup.isKeyWindow)
        XCTAssertTrue(window.isKeyWindow)
        click(Desktop.main)
        XCTAssertTrue(main.isKeyWindow)
        XCTAssertFalse(window.isKeyWindow)
    }

    func testTheUserMovesAWindowAndTurnsItFullScreen() throws {
        let window = try window()
        window.makeKeyAndOrderFront(nil)
        let host = try XCTUnwrap(presenter.host(of: window))
        draw(host)
        host.moved(to: WindowPlace(frame: CGRect(x: 30, y: 40, width: 100, height: 40)))
        host.moved(to: WindowPlace(frame: CGRect(x: 30, y: 40, width: 100, height: 40), state: .fullScreen))
        host.moved(to: WindowPlace(frame: CGRect(x: 30, y: 40, width: 100, height: 40)))
        XCTAssertEqual(window.seen, ["shown", "full true", "full false"])
        XCTAssertEqual(window.isFullScreen, false)
    }

    func testThePointerIsFoundFromEveryWindowOnScreensOfDifferentHeight() throws {
        let window = try window()
        window.makeKeyAndOrderFront(nil)
        let host = try XCTUnwrap(presenter.host(of: window))
        draw(host)
        Desktop.main.stands(at: CGPoint(x: 100, y: 50))
        host.stands(at: CGPoint(x: 1920, y: -400))
        Desktop.main.perform { mouse(0, 20, 30, 0, 0, 0) }
        XCTAssertEqual(main.convertPoint(fromScreen: LoomView.input.pointer), CGPoint(x: 20, y: 30))
        XCTAssertEqual(window.convertPoint(fromScreen: LoomView.input.pointer), CGPoint(x: -1800, y: 480))
        host.perform { mouse(0, 5, 6, 0, 0, 0) }
        XCTAssertEqual(window.convertPoint(fromScreen: LoomView.input.pointer), CGPoint(x: 5, y: 6))
        XCTAssertEqual(main.convertPoint(fromScreen: LoomView.input.pointer), CGPoint(x: 1825, y: -444))
    }

    func testAWindowThatFillsItsScreenStandsAtTheCornerItIsSeenAt() throws {
        let window = try window()
        window.makeKeyAndOrderFront(nil)
        let host = try XCTUnwrap(presenter.host(of: window)), normal = CGRect(x: 230, y: 40, width: 100, height: 40)
        draw(host)
        for state in [WindowPlace.State.maximized, .fullScreen] {
            host.stands(at: CGPoint(x: 230, y: 40))
            host.moved(to: WindowPlace(frame: normal))
            host.stands(at: CGPoint(x: 200, y: 0))
            host.moved(to: WindowPlace(frame: normal, state: state))
            XCTAssertEqual(window.origin, CGPoint(x: 200, y: 0))
            XCTAssertEqual(host.place?.frame, normal)
            host.moved(to: WindowPlace(frame: normal))
            host.stands(at: CGPoint(x: 230, y: 40))
            XCTAssertEqual(window.origin, CGPoint(x: 230, y: 40))
        }
    }

    func testTheMainWindowTurnsFullScreenOnce() {
        main.toggleFullScreen(nil)
        XCTAssertEqual(asked.map(\.0), [0])
        XCTAssertEqual(asked.map(\.1), [true])
        Desktop.main.moved(to: WindowPlace(frame: CGRect(x: 5, y: 5, width: 300, height: 200)))
        XCTAssertTrue(main.isShownFullScreen)
        Desktop.main.moved(to: WindowPlace(frame: CGRect(x: 5, y: 5, width: 300, height: 200), state: .fullScreen))
        XCTAssertEqual(main.seen, ["shown", "full true"])
        XCTAssertEqual(main.isFullScreen, true)
    }

    func testAWindowAskedForFullScreenEarlyTurnsWithItsFirstFrame() throws {
        Desktop.main.stage?.turn(fullScreen: false)
        asked = []
        main.toggleFullScreen(nil)
        let stage = try DesktopStage(main, title: "Main")
        stage.show()
        asked = []
        frame(300, 200, 1, 2)
        XCTAssertEqual(asked.map(\.1), [true])
    }
}
#endif
