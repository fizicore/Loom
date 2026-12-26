use super::{panes, window};
use gpui::{
    AnyWindowHandle, App, Bounds, DisplayId, Pixels, Point, Size, TitlebarOptions, Window, WindowBounds, WindowKind,
    point,
    popup::{PopupAnchor, PopupConstraintAdjustment, PopupGravity, PopupOptions},
    px, size,
};
use safer_ffi::prelude::*;
use std::{
    cell::{Cell, RefCell},
    collections::{HashMap, HashSet},
    time::{Duration, Instant},
};

const PATIENCE: Duration = Duration::from_secs(1);
const GRIP: f32 = 80.;
const LEAST: f32 = 100.;
const MOST: f32 = 8192.;

#[derive_ReprC]
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct LoomWindowPlace {
    pub state: u32,
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
}

#[derive(Clone, Copy, Default)]
struct Start {
    place: Option<LoomWindowPlace>,
    minimum: Option<Size<Pixels>>,
    buttons: Option<Point<Pixels>>,
    floats: bool,
    free: bool,
}

#[derive(Clone, Copy, Debug)]
pub struct Screen {
    pub id: DisplayId,
    pub frame: Bounds<Pixels>,
    pub work: Bounds<Pixels>,
    pub offset: Point<Pixels>,
}

#[derive(Default)]
pub struct Kept {
    display: Option<DisplayId>,
    last: Option<LoomWindowPlace>,
    corner: Option<Point<Pixels>>,
    turning: Option<(bool, Instant)>,
}

thread_local! {
    pub static SCREENS: RefCell<Vec<Screen>> = const { RefCell::new(Vec::new()) };
    static DISPLAY: Cell<Option<DisplayId>> = const { Cell::new(None) };
    static CHANGED: Cell<Option<extern "C" fn(LoomWindowPlace)>> = const { Cell::new(None) };
    static MOVED: Cell<Option<extern "C" fn(f32, f32)>> = const { Cell::new(None) };
    static STARTS: RefCell<HashMap<u32, Start>> = RefCell::default();
    static MOVES: RefCell<HashMap<u32, LoomWindowPlace>> = RefCell::default();
    static FREE: RefCell<HashSet<u32>> = RefCell::default();
    static SCALES: RefCell<HashMap<u32, f32>> = RefCell::default();
    static LAST: Cell<Option<LoomWindowPlace>> = const { Cell::new(None) };
    static CORNER: Cell<Option<Point<Pixels>>> = const { Cell::new(None) };
    static TURNING: Cell<Option<(bool, Instant)>> = const { Cell::new(None) };
}

pub fn swap(kept: &mut Kept) {
    kept.display = DISPLAY.replace(kept.display);
    kept.last = LAST.replace(kept.last);
    kept.corner = CORNER.replace(kept.corner);
    kept.turning = TURNING.replace(kept.turning);
}

impl LoomWindowPlace {
    fn of(bounds: WindowBounds) -> Self {
        let state = match bounds {
            WindowBounds::Windowed(_) => 0,
            WindowBounds::Maximized(_) => 1,
            WindowBounds::Fullscreen(_) => 2,
        };
        let Bounds { origin, size } = bounds.get_bounds();
        Self { state, x: origin.x.into(), y: origin.y.into(), width: size.width.into(), height: size.height.into() }
    }

    pub fn bounds(self) -> Option<Bounds<Pixels>> {
        let numbers = [self.x, self.y, self.width, self.height];
        (numbers.into_iter().all(f32::is_finite) && self.width > 0. && self.height > 0.)
            .then(|| Bounds::new(point(px(self.x), px(self.y)), size(px(self.width), px(self.height))))
    }

    fn frame(self) -> Option<Bounds<Pixels>> {
        self.bounds().map(|bounds| Bounds::new(bounds.origin, bounds.size.min(&size(px(MOST), px(MOST)))))
    }
}

pub fn extent(width: f32, height: f32) -> Size<Pixels> {
    size(px(width.clamp(LEAST, MOST)), px(height.clamp(LEAST, MOST)))
}

fn reachable(frame: Bounds<Pixels>, screens: &[Bounds<Pixels>]) -> bool {
    let grip = px(GRIP);
    screens.iter().any(|screen| {
        let shared = frame.intersect(screen);
        shared.size.width >= grip && shared.size.height >= grip && frame.origin.y >= screen.origin.y
    })
}

fn covered(frame: Bounds<Pixels>, screens: &[Bounds<Pixels>]) -> bool {
    let mut xs = std::iter::once(frame.left()).chain(screens.iter().map(|screen| screen.right()));
    let ys = std::iter::once(frame.top()).chain(screens.iter().map(|screen| screen.bottom()));
    xs.all(|x| ys.clone().all(|y| {
        let corner = point(x, y);
        !frame.contains(&corner) || screens.iter().any(|screen| screen.contains(&corner))
    }))
}

fn settled(frame: Bounds<Pixels>, screens: &[Bounds<Pixels>]) -> Bounds<Pixels> {
    let Some(main) = screens.first() else { return frame };
    if !reachable(frame, screens) {
        return Bounds::centered_at(main.center(), frame.size.min(&main.size));
    }
    let screen = most(frame, screens.iter().map(|screen| (screen, *screen))).unwrap_or(main);
    let size = frame.size.min(&screen.size);
    if size == frame.size || covered(frame, screens) {
        return frame;
    }
    let limit = point(screen.right() - size.width, screen.bottom() - size.height);
    Bounds::new(frame.origin.clamp(&screen.origin, &limit), size)
}

fn most<T>(frame: Bounds<Pixels>, screens: impl Iterator<Item = (T, Bounds<Pixels>)>) -> Option<T> {
    let shared = screens.map(|(id, screen)| {
        let size = frame.intersect(&screen).size;
        (id, f32::from(size.width) * f32::from(size.height))
    });
    shared.filter(|(_, area)| *area > 0.).reduce(|most, next| if next.1 > most.1 { next } else { most }).map(|(id, _)| id)
}

fn located(frame: Bounds<Pixels>, screens: &[Screen]) -> (Bounds<Pixels>, Option<DisplayId>) {
    let screen = most(frame, screens.iter().map(|screen| (screen, screen.frame)));
    let offset = screen.map(|screen| screen.offset).unwrap_or_default();
    (Bounds::new(frame.origin + offset, frame.size), screen.map(|screen| screen.id))
}

pub fn destination(frame: Bounds<Pixels>) -> (Bounds<Pixels>, Option<DisplayId>) {
    SCREENS.with_borrow(|screens| located(frame, screens))
}

fn listed(cx: &App) -> Vec<Screen> {
    let screens = SCREENS.with_borrow(Vec::clone);
    if !screens.is_empty() {
        return screens;
    }
    cx.primary_display().into_iter().chain(cx.displays())
        .map(|screen| Screen { id: screen.id(), frame: screen.bounds(), work: screen.visible_bounds(), offset: Point::default() }).collect()
}

fn offset(window: &Window, cx: &App) -> Point<Pixels> {
    SCREENS.with_borrow(|screens| {
        if screens.is_empty() {
            return Point::default();
        }
        let id = DISPLAY.get().or_else(|| window.display(cx).map(|display| display.id()));
        DISPLAY.set(id);
        screens.iter().find(|screen| Some(screen.id) == id).map(|screen| screen.offset).unwrap_or_default()
    })
}

pub fn title_bar(id: u32, title: String) -> TitlebarOptions {
    let buttons = STARTS.with_borrow(|starts| starts.get(&id).and_then(|start| start.buttons));
    TitlebarOptions { title: Some(title.into()), appears_transparent: buttons.is_some(), traffic_light_position: buttons }
}

fn anchored(frame: Bounds<Pixels>, parent: AnyWindowHandle, origin: Point<Pixels>) -> WindowKind {
    WindowKind::AnchoredPopup(PopupOptions {
        parent,
        anchor_rect: Bounds::new(frame.origin - origin, size(px(1.), px(1.))),
        anchor: PopupAnchor::TopLeft,
        gravity: PopupGravity::BottomRight,
        constraint_adjustment: PopupConstraintAdjustment::empty(),
        offset: point(px(0.), px(0.)),
        grab: false,
    })
}

#[cfg(target_os = "linux")]
fn is_wayland(window: &Window) -> bool {
    use raw_window_handle::{HasWindowHandle, RawWindowHandle};
    HasWindowHandle::window_handle(window).is_ok_and(|handle| matches!(handle.as_raw(), RawWindowHandle::Wayland(_)))
}

#[cfg(not(target_os = "linux"))]
fn is_wayland(_: &Window) -> bool {
    false
}

fn kind(id: u32, free: bool, frame: Bounds<Pixels>, parent: Option<(AnyWindowHandle, Point<Pixels>, bool)>) -> WindowKind {
    match parent {
        Some((.., true)) if free => {
            FREE.with_borrow_mut(|free| free.insert(id));
            WindowKind::Normal
        }
        Some((parent, origin, true)) => anchored(frame, parent, origin),
        _ => WindowKind::PopUp,
    }
}

pub fn floating(id: u32, cx: &mut App) -> Option<(Bounds<Pixels>, WindowKind)> {
    let start = STARTS.with_borrow_mut(|starts| if starts.get(&id)?.floats { starts.remove(&id) } else { None })?;
    let place = start.place.unwrap_or_default();
    let frame = LoomWindowPlace { width: place.width.max(1.), height: place.height.max(1.), ..place }.frame()?;
    let parent = panes::front(cx, |window| (window.window_handle(), corner(window), is_wayland(window)));
    Some((frame, kind(id, start.free, frame, parent)))
}

pub fn closed(id: u32) {
    FREE.with_borrow_mut(|free| free.remove(&id));
}

pub fn opening(id: u32, extent: Size<Pixels>, near: Option<DisplayId>, cx: &App) -> (WindowBounds, Option<Size<Pixels>>, Option<DisplayId>) {
    let start = STARTS.with_borrow_mut(|starts| starts.remove(&id)).unwrap_or_default();
    let least = start.minimum.unwrap_or_default();
    let saved = start.place.and_then(|place| Some((place.state, place.frame()?)));
    let Some((state, mut frame)) = saved else {
        return (WindowBounds::Windowed(Bounds::centered(near, extent.max(&least), cx)), start.minimum, near);
    };
    frame.size = frame.size.max(&least).max(&size(px(LEAST), px(LEAST)));
    let screens = listed(cx);
    let mut frame = settled(frame, &screens.iter().map(|screen| screen.work).collect::<Vec<_>>());
    frame.size = frame.size.max(&least);
    let (frame, display) = located(frame, &screens);
    let display = display.filter(|_| cfg!(target_os = "windows"));
    let bounds = match state {
        1 => WindowBounds::Maximized(frame),
        2 => WindowBounds::Fullscreen(frame),
        _ => WindowBounds::Windowed(frame),
    };
    (bounds, start.minimum, display)
}

pub fn scale(id: u32, window: &mut Window, cx: &mut App) {
    let wanted = SCALES.with_borrow(|scales| scales.get(&id).copied()).unwrap_or(1.);
    window.set_content_scale(wanted, cx);
}

#[cfg(target_os = "linux")]
pub fn on_screen(frame: Bounds<Pixels>, cx: &App) -> Bounds<Pixels> {
    let screens: Vec<_> = cx.primary_display().into_iter().chain(cx.displays()).map(|display| display.visible_bounds()).collect();
    settled(frame, &screens)
}

fn decoration(frame: Size<Pixels>, content: Size<Pixels>) -> Point<Pixels> {
    let side = (frame.width - content.width) / 2.;
    point(side, frame.height - content.height - side)
}

fn corner(window: &Window) -> Point<Pixels> {
    let frame = window.bounds();
    frame.origin + decoration(frame.size, window.visual_viewport_bounds().size)
}

pub fn move_asked(cx: &mut App) {
    let moves = MOVES.take();
    if moves.is_empty() {
        return;
    }
    panes::each_open(cx, |id, window| {
        let Some(place) = moves.get(&id) else { return };
        let Some(mut frame) = place.frame() else { return };
        if FREE.with_borrow(|free| free.contains(&id)) {
            let change = frame.size - window.visual_viewport_bounds().size;
            let stays = change.width.abs() < px(1.) && change.height.abs() < px(1.);
            return if stays { window.start_window_move() } else { window.resize(frame.size) };
        }
        let (whole, content) = (window.bounds().size, window.visual_viewport_bounds().size);
        frame.origin = frame.origin - decoration(whole, content);
        frame.size = frame.size + whole - content;
        let (frame, display) = destination(frame);
        window.set_bounds(frame, display);
    });
}

pub fn moved(window: &Window, cx: &App) {
    DISPLAY.set(None);
    report(window, cx);
}

pub fn report(window: &Window, cx: &App) {
    if TURNING.get().is_some_and(|(wanted, _)| wanted == window.is_fullscreen()) {
        TURNING.set(None);
    }
    if super::stay::hides_current() {
        return;
    }
    let offset = offset(window, cx);
    let corner = corner(window) - offset;
    if let Some(moved) = MOVED.get()
        && CORNER.replace(Some(corner)) != Some(corner)
    {
        moved(corner.x.into(), corner.y.into());
    }
    let Some(changed) = CHANGED.get() else { return };
    let mut place = LoomWindowPlace::of(window.window_bounds());
    place.x -= f32::from(offset.x);
    place.y -= f32::from(offset.y);
    if LAST.replace(Some(place)) != Some(place) {
        changed(place);
    }
}

#[cfg(all(test, feature = "capture"))]
pub fn forget() {
    SCREENS.take();
    DISPLAY.set(None);
    CHANGED.set(None);
    LAST.set(None);
    MOVED.set(None);
    CORNER.set(None);
}

pub fn turn(window: &Window, asked: Option<bool>) {
    let coming = TURNING.get().filter(|(_, since)| since.elapsed() < PATIENCE).map(|(wanted, _)| wanted);
    let current = coming.unwrap_or(window.is_fullscreen());
    let wanted = asked.unwrap_or(!current);
    if wanted != current {
        TURNING.set(Some((wanted, Instant::now())));
        window.toggle_fullscreen();
    }
}

#[ffi_export]
pub fn loom_host_on_place(changed: extern "C" fn(LoomWindowPlace)) {
    CHANGED.set(Some(changed));
}

#[ffi_export]
pub fn loom_host_on_corner(moved: extern "C" fn(f32, f32)) {
    MOVED.set(Some(moved));
}

#[ffi_export]
pub fn loom_host_place_window(id: u32, place: LoomWindowPlace) {
    if !panes::is_open(id) {
        STARTS.with_borrow_mut(|starts| starts.entry(id).or_default().place = Some(place));
    }
}

#[ffi_export]
pub fn loom_host_float_window(id: u32) {
    if !panes::is_open(id) {
        STARTS.with_borrow_mut(|starts| starts.entry(id).or_default().floats = true);
    }
}

#[ffi_export]
pub fn loom_host_free_window(id: u32) {
    if !panes::is_open(id) {
        STARTS.with_borrow_mut(|starts| starts.entry(id).or_default().free = true);
    }
}

#[ffi_export]
pub fn loom_host_reframe_window(id: u32, place: LoomWindowPlace) {
    if panes::is_open(id) {
        MOVES.with_borrow_mut(|moves| moves.insert(id, place));
        window::loom_host_signal();
    } else {
        loom_host_place_window(id, place);
    }
}

#[ffi_export]
pub fn loom_host_limit_window(id: u32, width: f32, height: f32) {
    if !panes::is_open(id) && width.is_finite() && height.is_finite() {
        STARTS.with_borrow_mut(|starts| starts.entry(id).or_default().minimum = Some(extent(width, height)));
    }
}

#[ffi_export]
pub fn loom_host_scale_window(id: u32, scale: f32) {
    if scale.is_finite() && scale > 0. {
        SCALES.with_borrow_mut(|scales| scales.insert(id, scale));
        window::loom_host_signal();
    }
}

#[ffi_export]
pub fn loom_host_cover_title_bar(id: u32, x: f32, y: f32) {
    if !panes::is_open(id) && x.is_finite() && y.is_finite() {
        STARTS.with_borrow_mut(|starts| starts.entry(id).or_default().buttons = Some(point(px(x), px(y))));
    }
}

#[ffi_export]
pub fn loom_host_move_window(clicks: u32) {
    window::ask_move(clicks);
}

#[ffi_export]
pub fn loom_host_full_screen(wanted: u32) {
    window::ask_full_screen(match wanted {
        0 => Some(false),
        1 => Some(true),
        _ => None,
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    use gpui::{AppContext, TestAppContext};

    fn bounds(x: f32, y: f32, width: f32, height: f32) -> Bounds<Pixels> {
        Bounds::new(point(px(x), px(y)), size(px(width), px(height)))
    }

    fn screen(id: DisplayId, frame: Bounds<Pixels>, shift: f32) -> Screen {
        Screen { id, frame, work: frame, offset: point(px(shift), px(0.)) }
    }

    #[test]
    fn a_window_off_every_screen_comes_back() {
        let screens = [bounds(0., 0., 1000., 800.), bounds(1000., 0., 1000., 800.)];
        let kept = [bounds(1200., 100., 400., 300.), bounds(-300., 100., 400., 300.), bounds(1900., 700., 400., 300.)];
        for frame in kept {
            assert_eq!(settled(frame, &screens), frame);
        }
        for frame in [bounds(2500., 100., 400., 300.), bounds(-390., 100., 400., 300.), bounds(100., -50., 400., 300.)] {
            assert_eq!(settled(frame, &screens), bounds(300., 250., 400., 300.));
        }
        assert_eq!(settled(bounds(5000., 0., 3000., 300.), &screens), bounds(0., 250., 1000., 300.));
        assert_eq!(settled(bounds(5000., 0., 300., 300.), &[]), bounds(5000., 0., 300., 300.));
    }

    #[test]
    fn a_large_window_fits_the_work_area_after_undocking() {
        let laptop = bounds(0., 0., 1920., 1080.);
        assert_eq!(settled(bounds(60., 40., 2300., 1300.), &[laptop]), laptop);
        let work = bounds(48., 40., 1872., 1040.);
        assert_eq!(settled(bounds(60., 90., 2300., 600.), &[work]), bounds(48., 90., 1872., 600.));
        assert_eq!(settled(bounds(1600., 60., 500., 1300.), &[work]), bounds(1420., 40., 500., 1040.));
        for kept in [bounds(60., 700., 500., 600.), bounds(48., 40., 936., 1040.)] {
            assert_eq!(settled(kept, &[work]), kept);
        }
    }

    #[test]
    fn a_window_can_span_screens_but_not_a_gap_between_them() {
        let main = bounds(0., 0., 1000., 800.);
        let side = bounds(1000., 0., 1200., 900.);
        let frame = bounds(600., 100., 1500., 600.);
        assert_eq!(settled(frame, &[main, side]), frame);
        let gap = bounds(1100., 0., 1200., 900.);
        assert_eq!(settled(frame, &[main, main, gap]), bounds(1100., 100., 1200., 600.));
        let below = bounds(0., 800., 1000., 800.);
        let tall = bounds(100., 300., 500., 1200.);
        assert_eq!(settled(tall, &[main, below]), tall);
    }

    #[test]
    fn a_large_restore_frame_fits_in_every_window_state() {
        TestAppContext::single().update(|cx| {
            let work = cx.primary_display().unwrap().visible_bounds();
            for state in 0..=2 {
                loom_host_place_window(90, LoomWindowPlace { state, x: 60., y: 40., width: 2300., height: 1300. });
                let (window, _, _) = opening(90, extent(500., 400.), None, cx);
                assert_eq!(LoomWindowPlace::of(window).state, state);
                assert_eq!(window.get_bounds(), work);
            }
            loom_host_limit_window(90, 2000., 500.);
            loom_host_place_window(90, LoomWindowPlace { state: 0, x: 60., y: 40., width: 2300., height: 1300. });
            let (window, least, _) = opening(90, extent(500., 400.), None, cx);
            assert_eq!(least, Some(extent(2000., 500.)));
            assert_eq!(window.get_bounds(), bounds(0., 0., 2000., 1080.));
        });
    }

    #[test]
    fn a_window_belongs_to_the_screen_that_holds_most_of_it() {
        let [main, side] = [DisplayId::new(1), DisplayId::new(2)];
        let screens = [screen(main, bounds(0., 0., 1920., 1080.), 0.), screen(side, bounds(-1080., -509., 1080., 1920.), 0.)];
        for (frame, id) in [
            (bounds(100., 100., 500., 400.), Some(main)),
            (bounds(-790., 227., 500., 400.), Some(side)),
            (bounds(-300., 100., 500., 400.), Some(side)),
            (bounds(-250., 100., 500., 400.), Some(main)),
            (bounds(5000., 100., 500., 400.), None),
        ] {
            assert_eq!(located(frame, &screens), (frame, id));
        }
    }

    #[test]
    fn a_window_opens_and_moves_to_the_middle_of_a_screen_of_another_scale() {
        TestAppContext::single().update(|cx| {
            let [main, side] = [DisplayId::new(1), DisplayId::new(2)];
            for shift in [1920., -960.] {
                let work = bounds(1920., 0., 1920., 1040.);
                let second = Screen { work, ..screen(side, bounds(1920., 0., 1920., 1080.), shift) };
                SCREENS.set(vec![screen(main, bounds(0., 0., 1920., 1080.), 0.), second]);
                let call = LoomWindowPlace { state: 0, x: 2520., y: 290., width: 720., height: 500. };
                let there = bounds(2520. + shift, 290., 720., 500.);
                loom_host_place_window(90, call);
                let (window, _, display) = opening(90, extent(500., 400.), None, cx);
                assert_eq!((window.get_bounds(), display), (there, cfg!(target_os = "windows").then_some(side)));
                assert_eq!(destination(call.frame().unwrap()), (there, Some(side)));
                loom_host_place_window(90, LoomWindowPlace { x: 1960., y: 20., width: 2300., height: 1300., ..call });
                let (window, _, _) = opening(90, extent(500., 400.), None, cx);
                assert_eq!(window.get_bounds(), bounds(1920. + shift, 0., 1920., 1040.));
            }
            SCREENS.take();
        });
    }

    #[test]
    fn a_place_is_told_in_the_coordinates_of_the_screens_of_the_app() {
        thread_local! { static TOLD: RefCell<Vec<[f32; 2]>> = const { RefCell::new(Vec::new()) }; }
        extern "C" fn changed(place: LoomWindowPlace) {
            TOLD.with_borrow_mut(|told| told.push([place.x, place.y]));
        }
        extern "C" fn corner(x: f32, y: f32) {
            TOLD.with_borrow_mut(|told| told.push([x, y]));
        }
        let mut cx = TestAppContext::single();
        let window = cx.add_window(|_, _| gpui::Empty);
        cx.update_window(window.into(), |_, window, cx| {
            let id = window.display(cx).unwrap().id();
            CHANGED.set(Some(changed));
            MOVED.set(Some(corner));
            window.set_bounds(bounds(1000., 20., 400., 300.), None);
            SCREENS.set(vec![screen(id, bounds(1920., 0., 1920., 1080.), -960.)]);
            moved(window, cx);
            SCREENS.take();
            moved(window, cx);
        })
        .unwrap();
        CHANGED.set(None);
        MOVED.set(None);
        assert_eq!(TOLD.take(), [[1960., 20.], [1960., 20.], [1000., 20.], [1000., 20.]]);
    }

    #[test]
    fn a_window_covers_its_title_bar_only_when_asked() {
        assert!(!title_bar(91, "Loom".into()).appears_transparent);
        loom_host_cover_title_bar(91, 19., 18.);
        loom_host_cover_title_bar(92, f32::NAN, 18.);
        let bar = title_bar(91, "Loom".into());
        assert_eq!((bar.title.as_deref(), bar.appears_transparent, bar.traffic_light_position), (Some("Loom"), true, Some(point(px(19.), px(18.)))));
        assert!(!title_bar(92, "Loom".into()).appears_transparent);
    }

    #[test]
    fn a_start_is_used_once_and_keeps_the_minimum() {
        TestAppContext::single().update(|cx| {
            loom_host_place_window(90, LoomWindowPlace { state: 1, x: 10., y: 20., width: 300., height: 200. });
            loom_host_limit_window(90, 320., 150.);
            let (first, least, _) = opening(90, extent(500., 400.), None, cx);
            assert_eq!(first, WindowBounds::Maximized(bounds(10., 20., 320., 200.)));
            assert_eq!(least, Some(extent(320., 150.)));
            let (second, least, _) = opening(90, extent(500., 400.), None, cx);
            assert_eq!((second.get_bounds().size, least), (extent(500., 400.), None));
            loom_host_place_window(90, LoomWindowPlace { state: 0, x: f32::NAN, y: 0., width: 300., height: 200. });
            assert_eq!(opening(90, extent(500., 400.), None, cx).0, second);
        });
    }

    #[test]
    fn a_floating_window_keeps_its_small_frame_and_never_takes_the_focus() {
        TestAppContext::single().update(|cx| {
            loom_host_place_window(91, LoomWindowPlace { state: 0, x: -5., y: 20., width: 60., height: 24. });
            assert!(floating(91, cx).is_none());
            loom_host_float_window(91);
            assert_eq!(floating(91, cx), Some((bounds(-5., 20., 60., 24.), WindowKind::PopUp)));
            assert!(floating(91, cx).is_none());
        });
    }

    #[test]
    fn a_floating_window_without_a_size_still_floats() {
        TestAppContext::single().update(|cx| {
            for (id, width) in [(92, 0.), (93, f32::NAN)] {
                loom_host_place_window(id, LoomWindowPlace { state: 0, x: 30., y: 20., width, height: 0. });
                loom_host_float_window(id);
                assert_eq!(floating(id, cx), Some((bounds(30., 20., 1., 1.), WindowKind::PopUp)));
            }
        });
    }

    #[test]
    fn a_floating_window_is_anchored_to_its_parent() {
        let mut cx = TestAppContext::single();
        let window = cx.add_window(|_, _| gpui::Empty);
        let WindowKind::AnchoredPopup(options) = anchored(bounds(130., 70., 60., 24.), window.into(), point(px(100.), px(50.))) else { panic!("not anchored") };
        assert_eq!(options.anchor_rect.origin, point(px(30.), px(20.)));
        assert!(!options.grab);
    }

    #[test]
    fn a_free_window_floats_and_leaves_its_parent_on_wayland() {
        let mut cx = TestAppContext::single();
        let parent = cx.add_window(|_, _| gpui::Empty).into();
        let (frame, corner) = (bounds(130., 70., 250., 140.), point(px(100.), px(50.)));
        assert_eq!(kind(94, true, frame, Some((parent, corner, true))), WindowKind::Normal);
        assert!(FREE.with_borrow(|free| free.contains(&94)));
        closed(94);
        for (id, free, parent) in [(95, true, Some((parent, corner, false))), (96, false, None), (97, true, None)] {
            assert_eq!(kind(id, free, frame, parent), WindowKind::PopUp);
        }
        assert!(matches!(kind(98, false, frame, Some((parent, corner, true))), WindowKind::AnchoredPopup(_)));
        assert!(FREE.with_borrow(HashSet::is_empty));
    }

    #[test]
    fn the_content_starts_below_the_title_bar() {
        let content = extent(1047., 708.);
        for (frame, corner) in [
            (content, point(px(0.), px(0.))),
            (extent(1047., 743.), point(px(0.), px(35.))),
            (extent(1049., 744.), point(px(1.), px(35.))),
        ] {
            assert_eq!(decoration(frame, content), corner);
        }
    }

    #[cfg(target_os = "windows")]
    #[test]
    fn the_app_is_told_where_windows_puts_the_content() {
        use raw_window_handle::{HasWindowHandle, RawWindowHandle};
        use winsafe::{EnumThreadWindows, GetCurrentThreadId, POINT};
        thread_local! { static SEEN: RefCell<Vec<(Point<Pixels>, Option<Point<Pixels>>)>> = const { RefCell::new(Vec::new()) }; }
        gpui_platform::application().run(|cx| {
            cx.spawn(async move |cx| {
                for titlebar in [Some(TitlebarOptions::default()), None] {
                    let options = gpui::WindowOptions {
                        window_bounds: Some(WindowBounds::Windowed(bounds(60., 60., 500., 400.))), titlebar, show: false, focus: false, ..Default::default()
                    };
                    let Ok(window) = cx.open_window(options, |_, cx| gpui::AppContext::new(cx, |_| gpui::Empty)).await else { continue };
                    let _ = window.update(cx, |_, window, _| {
                        let Ok(RawWindowHandle::Win32(handle)) = HasWindowHandle::window_handle(window).map(|handle| handle.as_raw()) else { return };
                        let (mut real, scale) = (None, window.scale_factor());
                        let _ = EnumThreadWindows(GetCurrentThreadId(), |found| {
                            if found.ptr() as isize == handle.hwnd.get() {
                                real = found.ClientToScreen(POINT::with(0, 0)).ok().map(|real| point(px(real.x as f32 / scale), px(real.y as f32 / scale)));
                            }
                            true
                        });
                        SEEN.with_borrow_mut(|seen| seen.push((corner(window), real)));
                    });
                }
                cx.update(|cx| cx.quit());
            })
            .detach();
        });
        for (told, real) in SEEN.take() {
            assert!(real.is_some_and(|real| (told.x - real.x).abs() <= px(1.) && (told.y - real.y).abs() <= px(1.)), "{told:?} instead of {real:?}");
        }
    }

    #[test]
    fn the_corner_of_a_window_is_told_apart_from_the_place_it_returns_to() {
        thread_local! {
            static CORNERS: RefCell<Vec<(f32, f32)>> = RefCell::default();
            static PLACES: RefCell<Vec<(u32, f32, f32)>> = RefCell::default();
        }
        extern "C" fn moved(x: f32, y: f32) {
            CORNERS.with_borrow_mut(|corners| corners.push((x, y)));
        }
        extern "C" fn changed(place: LoomWindowPlace) {
            PLACES.with_borrow_mut(|places| places.push((place.state, place.x, place.y)));
        }
        LAST.set(None);
        CORNER.set(None);
        MOVED.set(Some(moved));
        let mut cx = TestAppContext::single();
        let window = cx.add_window(|_, _| gpui::Empty);
        cx.update_window(window.into(), |_, window, cx| {
            window.set_bounds(bounds(30., -400., 400., 300.), None);
            report(window, cx);
            report(window, cx);
            CHANGED.set(Some(changed));
            window.set_bounds(bounds(1920., -400., 400., 300.), None);
            window.toggle_fullscreen();
            report(window, cx);
            window.toggle_fullscreen();
            report(window, cx);
        })
        .unwrap();
        CHANGED.set(None);
        MOVED.set(None);
        LAST.set(None);
        CORNER.set(None);
        assert_eq!(CORNERS.take(), [(30., -400.), (1920., -400.)]);
        assert_eq!(PLACES.take(), [(2, 1920., -400.), (0, 1920., -400.)]);
    }

    #[test]
    fn full_screen_turns_once_for_repeated_requests() {
        thread_local! {
            static GOT: RefCell<Vec<u32>> = RefCell::default();
        }
        extern "C" fn changed(place: LoomWindowPlace) {
            GOT.with_borrow_mut(|got| got.push(place.state));
        }
        TURNING.set(None);
        LAST.set(None);
        CHANGED.set(Some(changed));
        let mut cx = TestAppContext::single();
        let window = cx.add_window(|_, _| gpui::Empty);
        cx.update_window(window.into(), |_, window, cx| {
            report(window, cx);
            turn(window, Some(false));
            assert!(!window.is_fullscreen());
            turn(window, Some(true));
            turn(window, Some(true));
            assert!(window.is_fullscreen());
            report(window, cx);
            report(window, cx);
            turn(window, None);
            assert!(!window.is_fullscreen());
            report(window, cx);
        })
        .unwrap();
        CHANGED.set(None);
        LAST.set(None);
        assert_eq!(GOT.take(), [0, 2, 0]);
    }
}
