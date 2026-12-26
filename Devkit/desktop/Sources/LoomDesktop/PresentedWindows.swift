#if LOOM_PORTABLE
import CLoomHost
import Foundation
import LoomNavigation
import LoomRenderer
@_spi(LoomDesktop) import LoomUI

final class PresentedWindows: LoomWindowPresenter {
    private struct Shown {
        let host: HostWindow
        let floats: Bool
        var owner: LoomViewWindow?
    }

    static let shared = PresentedWindows()
    private weak var main: LoomViewWindow?
    private var runs = false
    private var waiting: [LoomPresentedWindow] = []
    private var shown: [ObjectIdentifier: Shown] = [:]
    private var owners: [LoomViewWindow] { [main].compactMap { $0 } + shown.values.filter { !$0.floats }.compactMap(\.host.presented) }
    private var keyOwner: LoomViewWindow? { owners.first(where: \.isKeyWindow) ?? shown.values.first { $0.host.presented?.isKeyWindow == true }?.owner }
    private var windows: [LoomViewWindow] { ([main] + shown.values.map(\.host.presented)).compactMap { $0 } }

    var hasKeyWindow: Bool { windows.contains(where: \.isKeyWindow) }

    func start(with stage: DesktopStage) {
        (main, runs) = (stage.window, true)
        Desktop.main.wasClosed = { [weak self] in self?.mainClosed() }
        loom_host_on_close { PresentedWindows.shared.allowsClosing(Desktop.windows[$0]) }
        let early = waiting
        waiting = []
        for window in early where window !== main { present(window) }
    }

    func end() {
        for window in shown.values.compactMap(\.host.presented) { withdraw(window) }
        (main, runs, waiting, Desktop.main.wasClosed) = (nil, false, [], nil)
    }

    func host(of window: LoomPresentedWindow) -> HostWindow? { window === main ? Desktop.main : shown[ObjectIdentifier(window)]?.host }

    func present(_ window: LoomPresentedWindow) {
        guard runs else {
            if !waiting.contains(where: { $0 === window }) { waiting.append(window) }
            return
        }
        guard host(of: window) == nil else { return }
        if !window.isBecomingKey { window.isKeyWindow = false }
        let size = window.frame.size, floats = !window.canBecomeKey
        do {
            let host = try Desktop.makeWindow { _ in
                let stage = try DesktopStage(window, title: window.title)
                stage.screen.paintsBackground = !floats
                stage.show()
            }
            shown[ObjectIdentifier(window)] = Shown(host: host, floats: floats, owner: floats ? keyOwner : nil)
            host.wasClosed = { [weak self, weak host] in
                guard let self, let host, host === self.host(of: window) else { return }
                forget(window)
                window.closedBySystem()
                settle()
            }
            if floats { loom_host_float_window(host.id) }
            if window.standsFree { loom_host_free_window(host.id) }
            host.open(window.title, size: size, at: window.origin == .zero && !floats ? nil : WindowPlace(frame: window.frame), minimumSize: window.minSize == .zero ? nil : window.minSize)
        } catch {
            Log.warn("\(error)")
        }
    }

    func withdraw(_ window: LoomPresentedWindow) {
        waiting.removeAll { $0 === window }
        guard let host = host(of: window) else { return window.isKeyWindow = false }
        host.close()
        forget(window)
        guard host !== Desktop.main else { return }
        host.wasClosed = nil
        host.ended()
    }

    func activate(_ window: LoomPresentedWindow) {
        guard let host = host(of: window) else { return }
        becameKey(window)
        host.whenOpen { loom_host_activate() }
    }

    func place(_ window: LoomPresentedWindow, _ frame: CGRect) {
        guard let host = host(of: window) else { return }
        loom_host_reframe_window(host.id, WindowPlace(frame: frame).hosted)
    }

    func setFullScreen(_ window: LoomPresentedWindow, _ full: Bool) { host(of: window)?.stage?.turn(fullScreen: full) }
    func setTitle(_ window: LoomPresentedWindow, _ title: String) {}

    func becameKey(_ window: LoomViewWindow) {
        guard runs, window.canBecomeKey else { return }
        for other in windows where other !== window { other.isKeyWindow = false }
        window.isKeyWindow = true
    }

    func allowsClosing(_ host: HostWindow?) -> Bool {
        guard let window = host === Desktop.main ? main as? LoomPresentedWindow : host?.presented else { return true }
        window.close()
        settle()
        return !window.isVisible
    }

    private func mainClosed() {
        if let main {
            forget(main)
            (main as? LoomPresentedWindow)?.closedBySystem()
        }
        settle()
    }

    private func forget(_ window: LoomViewWindow) {
        let owner = shown.removeValue(forKey: ObjectIdentifier(window))?.owner
        if window === main { main = nil }
        if window.isKeyWindow, let owner { RenderWindows.redraw(owner) }
        window.isKeyWindow = false
    }

    func settle() {
        let owners = owners
        for (id, popUp) in shown where popUp.floats {
            let isLeft = popUp.host.presented?.standsFree == true && !owners.contains { $0 === popUp.owner }
            let owner = (isLeft ? nil : popUp.owner) ?? keyOwner ?? owners.first
            shown[id]?.owner = owner
            guard !owners.contains(where: { $0 === owner }), let window = popUp.host.presented else { continue }
            withdraw(window)
            window.closedBySystem()
        }
    }
}

extension HostWindow {
    var presented: LoomPresentedWindow? { stage?.window as? LoomPresentedWindow }
}
#endif
