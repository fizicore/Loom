#if LOOM_PORTABLE
import Foundation
import LoomCore
import LoomCoreAnimation
import LoomNavigation

public protocol LoomWindowPresenter: AnyObject {
    func present(_ window: LoomPresentedWindow)
    func withdraw(_ window: LoomPresentedWindow)
    func activate(_ window: LoomPresentedWindow)
    func place(_ window: LoomPresentedWindow, _ frame: CGRect)
    func setFullScreen(_ window: LoomPresentedWindow, _ full: Bool)
    func setTitle(_ window: LoomPresentedWindow, _ title: String)
    var hasKeyWindow: Bool { get }
    func becameKey(_ window: LoomViewWindow)
}

public extension LoomWindowPresenter {
    func activate(_ window: LoomPresentedWindow) {}
    var hasKeyWindow: Bool { true }
    func becameKey(_ window: LoomViewWindow) {}
}

open class LoomPresentedWindow: LoomViewWindow {
    public static let willCloseNotification = Notification.Name("LoomPresentedWindowWillClose")
    public static weak var presenter: LoomWindowPresenter?

    private weak var popStart: WindowPopStart?
    private weak var popContent: LoomHostView? {
        willSet { if popContent !== newValue { popContent?.layer?.removeAnimation(forKey: LoomWindowPop.key) } }
    }

    public var name = "Window"
    open override var title: String { didSet { Self.presenter?.setTitle(self, title) } }
    public var minSize = CGSize.zero
    public var ignoresMouseEvents = false { didSet { if ignoresMouseEvents != oldValue { LoomHostMotion.requestFrame(in: self) } } }
    public var closeInterceptor: (() -> Bool)?
    public var onToggleFullScreen: ((Bool) -> Void)?
    public var _canBecomeKey = true
    public var standsFree = false
    public private(set) var isShownFullScreen = false
    @_spi(LoomDesktop) public private(set) var isBecomingKey = false

    open func shownChanged(_ shown: Bool) {}
    open func fullScreenChanged(_ full: Bool) {}
    open func willClose() {}

    private func show(_ shown: Bool) {
        if !shown { cancelPop() }
        isVisible = shown
        shownChanged(shown)
        shown ? Self.presenter?.present(self) : Self.presenter?.withdraw(self)
    }

    open override func makeKeyAndOrderFront(_ sender: Any?) {
        isBecomingKey = canBecomeKey
        show(true)
        isBecomingKey = false
        guard canBecomeKey else { return }
        super.makeKeyAndOrderFront(sender)
        Self.presenter?.activate(self)
    }

    open override var isFullScreen: Bool? { super.isFullScreen ?? isShownFullScreen }
    open override var canBecomeKey: Bool { _canBecomeKey }
    open override func orderFrontRegardless() { show(true) }
    public func orderFront(_ sender: Any?) { show(true) }
    public func orderOut(_ sender: Any?) { show(false) }

    open func close() {
        guard closeInterceptor?() != true else { return }
        announceClosing()
        show(false)
    }

    private func announceClosing() {
        willClose()
        NotificationCenter.default.post(name: Self.willCloseNotification, object: self)
    }

    public func toggleFullScreen(_ sender: Any?) {
        turned(fullScreen: !isShownFullScreen)
        Self.presenter?.setFullScreen(self, isShownFullScreen)
    }

    @_spi(LoomDesktop) public func turned(fullScreen: Bool) {
        guard fullScreen != isShownFullScreen else { return }
        isShownFullScreen = fullScreen
        onToggleFullScreen?(fullScreen)
        fullScreenChanged(fullScreen)
    }

    @_spi(LoomDesktop) public func closedBySystem() {
        guard isVisible else { return }
        announceClosing()
        isVisible = false
        shownChanged(false)
    }

    public func setFrame(_ frame: CGRect, display: Bool, animate: Bool = false) {
        self.frame = frame
        Self.presenter?.place(self, frame)
    }

    open override func setFrameOrigin(_ origin: CGPoint) { setFrame(CGRect(origin: origin, size: frame.size), display: true) }
    public func slide(by offset: CGSize) { setFrame(frame.offsetBy(dx: offset.width, dy: offset.height), display: true) }

    public func fill(with content: LoomHostView) {
        root.subviews.forEach { $0.removeFromSuperview() }
        (content.frame, content.autoresizingMask) = (root.bounds, [.width, .height])
        root.addSubview(content)
    }
}

public final class LoomPopoverSurface {
    public enum Motion { case classic, reveal, bottomRight }

    private static let keys = ["popoverOpacity", "popoverPosition", "popoverScale", "popoverBounds", "popoverX", "popoverWidth"]
    private let view: LoomHostView
    private let shadow = LoomMenuShadowLayer(radius: 4, opacity: 0.3)
    private let shade: LoomLayerView
    private let tinted: Bool
    private let takesInput: Bool
    private let restore: () -> Void

    public init(_ host: LoomHost, in parent: LoomHost, frame: CGRect, corner: CGFloat, background: LoomColor) {
        let view = host.hostView ?? LoomHostView(frame: frame), old = (view.frame, view.autoresizingMask, view.cornerRadius, view.masksToBounds, view.backgroundColor, view.userInteractionEnabled)
        (self.view, shade) = (view, LoomLayerView(shadow))
        (tinted, takesInput) = (view.backgroundColor.alpha == 0, view.userInteractionEnabled)
        restore = { (view.frame, view.autoresizingMask, view.cornerRadius, view.masksToBounds, view.backgroundColor, view.userInteractionEnabled) = old }
        (view.autoresizingMask, view.masksToBounds) = ([], true)
        tint(background)
        move(to: frame, corner: corner)
        for part in [shade, view] { parent.hostView?.addSubview(part) }
    }

    public func move(to frame: CGRect, corner: CGFloat) {
        (view.frame, view.cornerRadius, shade.frame) = (frame, corner, frame)
        shadow.update(roundedRect: shade.bounds, cornerRadius: corner)
    }

    public func tint(_ background: LoomColor) { if tinted { view.backgroundColor = background } }

    public func appear(_ motion: Motion, from source: CGRect, of owner: LoomHost, completion: @escaping (Bool) -> Void) {
        guard let owner = owner.hostView, let parent = view.superview, let layer = view.layer else { return completion(true) }
        let frame = view.frame, bounds = layer.bounds, anchor = layer.anchorPoint
        view.userInteractionEnabled = takesInput
        if motion == .bottomRight {
            let corner = CGRect(x: bounds.width * 0.5, y: bounds.height * 0.7, width: bounds.width * 0.5, height: bounds.height * 0.3)
            let part = LoomLayerPart(showing: corner, of: bounds, anchor: anchor), reveal = { LoomCurve.timed(.bezier(0, 0.55, 0.45, 1), duration: $0, delay: 0) }
            show(part.across, on: layer, reveal(0.12), bounds: "popoverWidth", position: "popoverX")
            show(part.down, on: layer, reveal(0.18), bounds: "popoverBounds", position: "popoverPosition")
            layer.apply(reveal(0.06), keyPath: "opacity", from: 0, to: 1, key: "popoverOpacity")
            shadow.apply(reveal(0.2), keyPath: "opacity", from: 0, to: 1, completion: completion)
            return
        }
        let start = owner.convert(source, to: parent), fade = LoomCurve.timed(.named("easeOut"), duration: 0.2, delay: 0)
        shadow.apply(fade, keyPath: "opacity", from: 0, to: 1)
        if motion == .reveal {
            let part = LoomLayerPart(showing: start.offsetBy(dx: -frame.minX, dy: -frame.minY), of: bounds, anchor: anchor)
            return show(part, on: layer, .spring(response: 0.25, bounce: 0), bounds: "popoverBounds", position: "popoverPosition", completion: completion)
        }
        let spring = LoomCurve.spring(response: 0.4, bounce: 0), scale: CGFloat = 0.1, middle = CGPoint(x: start.midX, y: start.midY)
        for (part, position, size) in [(layer, "popoverPosition", "popoverScale"), (shadow, "position", "transform.scale")] {
            let offset = LoomLayerPart.offset(centering: frame, on: middle, scale: scale, anchor: part.anchorPoint)
            part.apply(spring, keyPath: "position", from: offset, to: CGPoint.zero, key: position, additive: true)
            part.apply(spring, keyPath: "transform.scale", from: scale, to: 1, key: size)
        }
        layer.apply(fade, keyPath: "opacity", from: 0, to: 1, key: "popoverOpacity", completion: completion)
    }

    private func show(_ part: LoomLayerPart, on layer: SimpleLayer, _ curve: LoomCurve, bounds: String, position: String, completion: ((Bool) -> Void)? = nil) {
        layer.apply(curve, keyPath: "position", from: part.position, to: CGPoint.zero, key: position, additive: true)
        layer.apply(curve, keyPath: "bounds", from: part.bounds, to: CGRect.zero, key: bounds, additive: true, completion: completion)
    }

    public func fade(completion: @escaping () -> Void) {
        let curve = LoomCurve.timed(.named("easeOut"), duration: 0.15, delay: 0)
        view.userInteractionEnabled = false
        shadow.apply(curve, keyPath: "opacity", to: 0, removeOnCompletion: false)
        guard let layer = view.layer else { return completion() }
        layer.apply(curve, keyPath: "opacity", to: 0, key: "popoverOpacity", removeOnCompletion: false) { _ in completion() }
    }

    public func remove() {
        for key in Self.keys { view.layer?.removeAnimation(forKey: key) }
        shadow.removeAllAnimations()
        for part in [shade, view] { part.removeFromSuperview() }
        restore()
    }
}

public final class LoomFloatingPicture {
    private let view = LoomLayerView(SimpleLayer())

    public init(_ image: LoomPixelImage, frame: CGRect, in window: LoomViewWindow?) {
        view.hosted.contents = image
        view.frame = frame
        window?.root.addSubview(view)
    }

    public var shown: (frame: CGRect, alpha: CGFloat) { (view.shownFrame, CGFloat(view.shownOpacity)) }
    public func move(to frame: CGRect, alpha: CGFloat) { (view.frame, view.alphaValue) = (frame, alpha) }

    deinit { view.removeFromSuperview() }
}

open class LoomPictureLayer: LoomLayerProvider {
    public let layer = SimpleLayer()
    public var onResize: ((CGSize) -> Void)?
    public var nativeContent: LoomHostLayer { layer }
    public init(_ onResize: ((CGSize) -> Void)? = nil) { self.onResize = onResize }

    public func update(_ element: Element, size: CGSize, scale: CGFloat, space: LoomColorSpace, theme: LoomTheme) {
        guard layer.bounds.size != size else { return }
        layer.bounds.size = size
        onResize?(size)
    }

    public func setImage(_ image: LoomPixelImage?, scale: CGFloat) { (layer.contents, layer.contentsScale) = (image, scale) }

    public func fadeOut(duration: Double, animated: Bool) {
        let transition: ContainedViewLayoutTransition = animated ? .animated(duration: duration, curve: .easeOut) : .immediate
        transition.updateAlpha(layer: layer, alpha: 0)
    }
}

public extension LoomHostView {
    func trackHover(moved: ((CGPoint?) -> Void)? = nil, exited: @escaping () -> Void = {}) -> LoomEventMonitor {
        var inside = false
        return LoomView.input.monitor([.entered, .moved, .exited]) { [weak self] event in
            guard let self else { return false }
            let here = window != nil && event.eventWindow === window
            if event.eventKind == .exited && !here { return false }
            if here && event.eventKind != .exited && !isHiddenOrHasHiddenAncestor {
                let point = convert(event.locationInWindow, from: nil)
                if bounds.contains(point) {
                    inside = true
                    moved?(point)
                    return false
                }
            }
            if inside {
                inside = false
                moved?(nil)
                exited()
            }
            return false
        }
    }
}
public enum LoomWindowPop {
    public static let scale = WindowPopScale.away
    package static let key = "loom.windowPop"
    package static let fadeKey = "loom.windowPop.fade"
    package static let waitKey = "loom.windowPop.wait"
    package static var reducesMotion: () -> Bool = { LoomView.input.reducesMotion }
    fileprivate static let motion = WindowPopMotion<LoomPresentedWindow>()

    public static func show(_ window: LoomPresentedWindow, content: LoomHostView?, fade: Double = LoomWindowPopTiming.fade, scaleDuration: Double = LoomWindowPopTiming.scale) {
        motion.show(window, content: content, fade: fade, scale: scaleDuration)
    }

    public static func hide(_ window: LoomPresentedWindow, content: LoomHostView?, duration: Double = LoomWindowPopTiming.hide, completion: (() -> Void)? = nil) {
        motion.hide(window, content: content, duration: duration, completion: completion)
    }
}

private extension SimpleLayer {
    func isPlaying(_ key: String) -> Bool { animationKeys()?.contains(key) == true }
}

private final class WindowPopStart: LoomHostMotionPlayer {
    private(set) weak var movesIn: LoomHostWindow?
    let isWaiting = true
    private let play: () -> Void

    init(in window: LoomPresentedWindow, _ play: @escaping () -> Void) { (movesIn, self.play) = (window, play) }

    func advance(to _: TimeInterval) -> Bool {
        guard let window = movesIn as? LoomPresentedWindow, window.root.layer?.isPlaying(LoomWindowPop.waitKey) == true else { return false }
        guard window.isVisible else { window.cancelPop(); return false }
        guard window.system?.isOpen(window) != false else { return true }
        play()
        return false
    }
}

extension LoomPresentedWindow: WindowPopHost {
    fileprivate func cancelPop() {
        LoomWindowPop.motion.cancel(self)
        stopWaiting()
        endPop(popContent)
    }

    private func stopWaiting() {
        if let popStart { LoomHostMotion.stop(popStart) }
        popStart = nil
        root.layer?.removeAnimation(forKey: LoomWindowPop.waitKey)
    }

    package func startPop(_ content: LoomHostView?) {
        stopWaiting()
        if system?.isOpen(self) == false { endPop(popContent) }
        popContent = content
        guard let layer = root.layer, !layer.isPlaying(LoomWindowPop.fadeKey), content?.layer?.isPlaying(LoomWindowPop.key) != true else { return }
        layer.apply(.timed(.named("linear"), duration: 0, delay: 0), keyPath: "opacity", from: 0, to: 0, key: LoomWindowPop.waitKey, removeOnCompletion: false)
    }

    package func whenOpen(_ play: @escaping () -> Void) {
        guard system?.isOpen(self) == false else { return play() }
        let start = WindowPopStart(in: self, play)
        popStart = start
        LoomHostMotion.play(start)
    }

    package func scalePop(_ content: LoomHostView, hiding: Bool, _ curve: LoomCurve) {
        popContent = content
        guard let layer = content.layer else { return }
        guard let pop = WindowPopScale(hiding: hiding, reducesMotion: LoomWindowPop.reducesMotion(), size: content.frame.size, anchor: layer.anchorPoint, scale: backingScaleFactor) else {
            layer.removeAnimation(forKey: LoomWindowPop.key)
            return
        }
        layer.apply(curve, keyPath: "transform", from: layer.isPlaying(LoomWindowPop.key) ? nil : pop.from, to: pop.to, key: LoomWindowPop.key, removeOnCompletion: !pop.holds)
    }

    package func fadePop(to opacity: CGFloat, _ timing: LoomTiming, duration: Double, completion: @escaping () -> Void) {
        root.layer?.apply(.timed(timing, duration: duration, delay: 0), keyPath: "opacity", to: opacity, key: LoomWindowPop.fadeKey, removeOnCompletion: opacity == 1) { _ in LoomHostMotion.later(0, completion) }
        stopWaiting()
    }

    package func endPop(_: LoomHostView?) {
        root.layer?.removeAnimation(forKey: LoomWindowPop.fadeKey)
        popContent = nil
    }
}
#endif
