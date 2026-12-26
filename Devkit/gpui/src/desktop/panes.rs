use super::{access, drops, field, frame, group, held_keys, media, place, pointer, shader, stage, surface, window};
use gpui::{AnyWindowHandle, App, DisplayId, Window};
use safer_ffi::prelude::*;
use std::{
    cell::{Cell, RefCell},
    collections::HashMap,
    mem::take,
};

#[derive(Default)]
struct Kept {
    access: access::Kept,
    drops: drops::Kept,
    field: field::Kept,
    frame: frame::Kept,
    group: group::Kept,
    held_keys: held_keys::Kept,
    place: place::Kept,
    pixels: media::PixelCache,
    pointer: pointer::Pointer,
    shader: shader::Store,
    stage: stage::Stage,
    surface: surface::Kept,
    window: window::Kept,
}

impl Kept {
    fn swap(&mut self) {
        access::swap(&mut self.access);
        drops::swap(&mut self.drops);
        field::swap(&mut self.field);
        frame::swap(&mut self.frame);
        group::swap(&mut self.group);
        held_keys::swap(&mut self.held_keys);
        place::swap(&mut self.place);
        media::swap(&mut self.pixels);
        pointer::swap(&mut self.pointer);
        shader::swap(&mut self.shader);
        stage::swap(&mut self.stage);
        surface::swap(&mut self.surface);
        window::swap(&mut self.window);
    }
}

struct Pane {
    id: u32,
    window: AnyWindowHandle,
    active: bool,
    visible: bool,
    shielded: bool,
}

pub struct Asked {
    pub id: u32,
    pub title: String,
    pub width: f32,
    pub height: f32,
}

#[derive(Clone, Copy)]
struct Hooks {
    shown: extern "C" fn(u32),
    closed: extern "C" fn(u32),
}

thread_local! {
    static HOOKS: Cell<Option<Hooks>> = const { Cell::new(None) };
    static MAY_CLOSE: Cell<Option<extern "C" fn(u32) -> bool>> = const { Cell::new(None) };
    static CURRENT: Cell<u32> = const { Cell::new(0) };
    static FRONT: Cell<u32> = const { Cell::new(0) };
    static OPEN: RefCell<Vec<Pane>> = const { RefCell::new(Vec::new()) };
    static KEPT: RefCell<HashMap<u32, Kept>> = RefCell::default();
    static ASKED: RefCell<Vec<Asked>> = const { RefCell::new(Vec::new()) };
    static OPENING: RefCell<Vec<u32>> = const { RefCell::new(Vec::new()) };
    static CLOSING: RefCell<Vec<u32>> = const { RefCell::new(Vec::new()) };
}

pub fn current() -> u32 {
    CURRENT.get()
}

pub fn is_open(id: u32) -> bool {
    OPEN.with_borrow(|open| open.iter().any(|pane| pane.id == id))
}

#[cfg(target_os = "linux")]
pub fn is_front(id: u32) -> bool {
    FRONT.get() == id
}

pub fn is_opening() -> bool {
    !(OPENING.with_borrow(Vec::is_empty) && ASKED.with_borrow(Vec::is_empty))
}

pub fn free() -> u32 {
    OPEN.with_borrow(|open| open.iter().map(|pane| pane.id + 1).max().unwrap_or(0))
}

pub fn handle(id: u32) -> Option<AnyWindowHandle> {
    OPEN.with_borrow(|open| open.iter().find(|pane| pane.id == id).map(|pane| pane.window))
}

pub fn windows() -> Vec<AnyWindowHandle> {
    OPEN.with_borrow(|open| open.iter().map(|pane| pane.window).collect())
}

pub fn opened(id: u32, window: &Window) {
    #[cfg(target_os = "windows")]
    super::window_handle::opened(id, window);
    super::shield::cover();
    OPENING.with_borrow_mut(|opening| opening.retain(|opening| *opening != id));
    let pane = Pane { id, window: window.window_handle(), active: false, visible: true, shielded: false };
    let first = OPEN.with_borrow_mut(|open| {
        open.push(pane);
        open.len() == 1
    });
    if first {
        FRONT.set(id);
        if CURRENT.replace(id) != id {
            shown(id);
        }
    } else {
        select(id);
    }
}

pub fn closed(id: u32) {
    super::stay::closed(id);
    super::place::closed(id);
    #[cfg(target_os = "windows")]
    super::window_handle::closed(id);
    #[cfg(any(target_os = "linux", target_os = "windows"))]
    super::window_icon::closed(id);
    let (shielded, next) = OPEN.with_borrow_mut(|open| {
        let Some(at) = open.iter().position(|pane| pane.id == id) else { return (false, None) };
        let shielded = open.remove(at).shielded;
        (shielded, open.iter().find(|pane| pane.id == FRONT.get()).or(open.last()).map(|pane| pane.id))
    });
    match next {
        Some(next) => {
            if FRONT.get() == id {
                FRONT.set(next);
            }
            if CURRENT.get() == id {
                select(next);
            }
        }
        None if !is_opening() => return,
        None => Kept::default().swap(),
    }
    drop(KEPT.with_borrow_mut(|kept| kept.remove(&id)));
    if shielded {
        window::shield_unless_asked(OPEN.with_borrow(|open| open.iter().any(|pane| pane.id == CURRENT.get() && pane.shielded)));
        window::loom_host_signal();
    }
    gone(id);
}

pub fn failed(id: u32) {
    OPENING.with_borrow_mut(|opening| opening.retain(|opening| *opening != id));
    CLOSING.with_borrow_mut(|closing| closing.retain(|closing| *closing != id));
    if !is_open(id) {
        gone(id);
    }
    surface::recycle_unused();
}

fn gone(id: u32) {
    if let Some(hooks) = HOOKS.get() {
        (hooks.closed)(id);
    }
}

fn shown(id: u32) {
    if let Some(hooks) = HOOKS.get() {
        (hooks.shown)(id);
    }
}

fn select(id: u32) {
    let old = CURRENT.get();
    if old == id || !is_open(id) {
        return;
    }
    let mut kept = KEPT.with_borrow_mut(|kept| kept.remove(&id)).unwrap_or_default();
    kept.swap();
    KEPT.with_borrow_mut(|all| all.insert(old, kept));
    CURRENT.set(id);
    shown(id);
}

pub fn enter(window: &Window) {
    let handle = window.window_handle();
    let id = OPEN.with_borrow(|open| match open.as_slice() {
        [] | [_] => None,
        open => open.iter().find(|pane| pane.window == handle).map(|pane| pane.id),
    });
    if let Some(id) = id {
        select(id);
    }
}

pub fn enter_front() {
    select(FRONT.get());
}

pub fn front<T>(cx: &mut App, read: impl FnOnce(&mut Window) -> T) -> Option<T> {
    let front = OPEN.with_borrow(|open| open.iter().find(|pane| pane.id == FRONT.get()).map(|pane| pane.window))?;
    front.update(cx, |_, window, _| read(window)).ok()
}

pub fn front_display(cx: &mut App) -> Option<DisplayId> {
    let front = OPEN.with_borrow(|open| open.iter().find(|pane| pane.id == FRONT.get()).map(|pane| pane.window))?;
    front.update(cx, |_, window, cx| window.display(cx).map(|display| display.id())).ok().flatten()
}

pub fn report(window: &Window) -> (bool, bool) {
    let (handle, active, visible) = (window.window_handle(), window.is_window_active(), window.is_visible());
    OPEN.with_borrow_mut(|open| {
        if let Some(pane) = open.iter_mut().find(|pane| pane.window == handle) {
            (pane.active, pane.visible) = (active, visible);
            if active {
                FRONT.set(pane.id);
            }
        }
        (open.iter().any(|pane| pane.active), open.iter().any(|pane| pane.visible))
    })
}

#[ffi_export]
pub fn loom_window_hidden(id: u32) -> bool {
    OPEN.with_borrow(|open| open.iter().any(|pane| pane.id == id && !pane.visible))
}

#[ffi_export]
pub fn loom_app_active() -> bool {
    OPEN.with_borrow(|open| open.iter().any(|pane| pane.active))
}

pub fn may_close(id: u32) -> bool {
    MAY_CLOSE.get().is_none_or(|ask| ask(id))
}

pub fn each_open(cx: &mut App, mut change: impl FnMut(u32, &mut Window)) {
    let open = OPEN.with_borrow(|open| open.iter().map(|pane| (pane.id, pane.window)).collect::<Vec<_>>());
    for (id, handle) in open {
        let _ = handle.update(cx, |_, window, _| change(id, window));
    }
}

pub fn shield(wanted: bool) -> bool {
    OPEN.with_borrow_mut(|open| {
        if let Some(pane) = open.iter_mut().find(|pane| pane.id == CURRENT.get()) {
            pane.shielded = wanted;
        }
        wanted || open.iter().any(|pane| pane.shielded)
    })
}

pub fn share_requests() {
    KEPT.with_borrow_mut(|kept| kept.values_mut().for_each(|kept| window::share(&mut kept.window)));
}

#[ffi_export]
pub fn loom_host_asks() -> bool {
    let current = CURRENT.get();
    OPEN.with_borrow(|open| {
        open.iter().any(|pane| if pane.id == current { window::asks() } else { KEPT.with_borrow(|kept| kept.get(&pane.id).is_some_and(|kept| kept.window.waits())) })
    })
}

pub fn settle_others(cx: &mut App) {
    let waiting = KEPT.with_borrow(|kept| kept.iter().filter(|(_, kept)| kept.window.waits()).map(|(id, _)| *id).collect::<Vec<_>>());
    for id in waiting {
        let Some(handle) = OPEN.with_borrow(|open| open.iter().find(|pane| pane.id == id).map(|pane| pane.window)) else { continue };
        cx.defer(move |cx| {
            let _ = handle.update(cx, |_, window, cx| window::settle(window, cx));
        });
    }
}

pub fn asked() -> Vec<Asked> {
    let (withdrawn, asked) = CLOSING.with_borrow_mut(|closing| {
        let (withdrawn, asked): (Vec<_>, Vec<_>) = ASKED.with_borrow_mut(take).into_iter().partition(|asked| closing.contains(&asked.id));
        closing.retain(|id| withdrawn.iter().all(|asked| asked.id != *id));
        (withdrawn, asked)
    });
    withdrawn.iter().for_each(|asked| gone(asked.id));
    OPENING.with_borrow_mut(|opening| opening.extend(asked.iter().map(|asked| asked.id)));
    if !withdrawn.is_empty() {
        surface::recycle_unused();
    }
    asked
}

#[cfg(feature = "capture")]
pub fn drop_asked() {
    ASKED.take();
}

pub fn close_asked(cx: &mut App) {
    for id in CLOSING.with_borrow_mut(take) {
        let handle = OPEN.with_borrow(|open| open.iter().find(|pane| pane.id == id).map(|pane| pane.window));
        if let Some(handle) = handle {
            let _ = handle.update(cx, |_, window, _| window.remove_window());
        } else if OPENING.with_borrow(|opening| opening.contains(&id)) {
            CLOSING.with_borrow_mut(|closing| closing.push(id));
        }
    }
}

#[ffi_export]
pub fn loom_host_on_window(shown: extern "C" fn(u32), closed: extern "C" fn(u32)) {
    HOOKS.set(Some(Hooks { shown, closed }));
}

#[ffi_export]
pub fn loom_host_on_close(ask: extern "C" fn(u32) -> bool) {
    MAY_CLOSE.set(Some(ask));
}

#[ffi_export]
pub fn loom_host_open_window(id: u32, title: char_p::Ref<'_>, width: f32, height: f32) {
    ASKED.with_borrow_mut(|asked| asked.push(Asked { id, title: title.to_str().to_owned(), width, height }));
    window::loom_host_signal();
}

#[ffi_export]
pub fn loom_host_close_window(id: u32) {
    CLOSING.with_borrow_mut(|closing| closing.push(id));
    window::loom_host_signal();
}

#[ffi_export]
pub fn loom_host_select_window(id: u32) -> u32 {
    let old = CURRENT.get();
    select(id);
    old
}

#[ffi_export]
pub fn loom_host_redraw_window(id: u32) {
    if CURRENT.get() == id {
        window::redraw_alone();
    } else if is_open(id) {
        KEPT.with_borrow_mut(|kept| kept.entry(id).or_default().window.redraw_alone());
    }
}

#[cfg(all(test, feature = "capture"))]
mod tests {
    use super::{super::text, *};
    use gpui::{
        AppContext, InputHandler, KeyDownEvent, KeyUpEvent, Keystroke, MouseMoveEvent, PlatformInput, TestAppContext, VisualTestContext, point, px, size,
    };

    #[derive(Debug, PartialEq)]
    enum Got {
        Frame(u32, f32),
        Move(u32, f32),
        Key(u32),
        Text(u32, u32),
        Up(u32),
        Shown(u32),
        Closed(u32),
    }

    thread_local! {
        static GOT: RefCell<Vec<Got>> = RefCell::default();
        static ASKS: Cell<Option<u32>> = const { Cell::new(None) };
        static STEPS: Cell<bool> = const { Cell::new(false) };
    }

    fn got(value: Got) {
        GOT.with_borrow_mut(|got| got.push(value));
    }

    extern "C" fn frame(width: f32, _: f32, _: f32, _: f64) {
        got(Got::Frame(current(), width));
        if STEPS.get() {
            window::loom_host_redraw();
            window::loom_host_drawing();
        }
    }
    extern "C" fn mouse(_: u32, x: f32, _: f32, _: u32, _: u32, _: u32) {
        got(Got::Move(current(), x));
        if let Some(id) = ASKS.take() {
            let old = loom_host_select_window(id);
            window::loom_host_redraw();
            loom_host_select_window(old);
        }
    }
    extern "C" fn scroll(_: f32, _: f32, _: f32, _: f32, _: bool) {}
    extern "C" fn key(_: u32, _: u32, _: u32) {
        got(Got::Key(current()));
    }
    extern "C" fn edited(_: u32, session: u32, _: u32, _: u32, _: char_p::Raw, _: u32, _: u32) {
        got(Got::Text(current(), session));
    }
    extern "C" fn released(_: char_p::Raw) {
        got(Got::Up(current()));
    }
    extern "C" fn place(_: u32, _: u32, _: u32) -> field::LoomHostRect {
        field::LoomHostRect::default()
    }
    extern "C" fn index(_: u32, _: f32, _: f32) -> u32 {
        u32::MAX
    }
    extern "C" fn shown(id: u32) {
        got(Got::Shown(id));
    }
    extern "C" fn closed(id: u32) {
        got(Got::Closed(id));
    }

    fn draw(cx: &mut TestAppContext, window: AnyWindowHandle) {
        cx.update_window(window, |_, window, cx| {
            window.refresh();
            window.draw(cx).clear(cx);
        })
        .unwrap();
        cx.run_until_parked();
    }

    fn two(test: impl FnOnce(&mut TestAppContext, AnyWindowHandle, AnyWindowHandle)) {
        let _guard = media::tests::exclusive();
        surface::recycle();
        window::install_hooks(frame, mouse, scroll, key);
        field::loom_host_text_input(edited, place, index);
        loom_host_on_window(shown, closed);
        let mut cx = TestAppContext::builder().with_text_system(gpui_platform::current_text_system()).build();
        let first = cx.open_window(size(px(480.), px(320.)), window::screen_view).into();
        let second = cx.open_window(size(px(300.), px(200.)), window::screen_view).into();
        draw(&mut cx, first);
        draw(&mut cx, second);
        GOT.take();
        test(&mut cx, first, second);
        drop(cx);
        HOOKS.set(None);
        GOT.take();
        assert_eq!(surface::live(), 0);
        assert!(windows().is_empty() && KEPT.with_borrow(HashMap::is_empty));
    }

    fn moves(cx: &mut TestAppContext, window: AnyWindowHandle, x: f32) {
        let event = MouseMoveEvent { position: point(px(x), px(10.)), pressed_button: None, modifiers: Default::default() };
        cx.update_window(window, |_, window, cx| window.dispatch_event(PlatformInput::MouseMove(event), cx)).unwrap();
    }

    fn types(cx: &mut TestAppContext, window: AnyWindowHandle) {
        cx.update_window(window, |_, window, cx| {
            window.dispatch_keystroke(Keystroke::parse("w->w").unwrap(), cx);
        })
        .unwrap();
    }

    #[test]
    fn one_window_is_scaled_and_the_other_is_not() {
        use super::super::place as scales;
        two(|cx, first, second| {
            scales::loom_host_scale_window(1, 1.25);
            scales::loom_host_scale_window(1, f32::NAN);
            for (id, window) in [(0, first), (1, second)] {
                cx.update_window(window, |_, window, cx| scales::scale(id, window, cx)).unwrap();
            }
            draw(cx, first);
            draw(cx, second);
            let widths = GOT.take().into_iter().filter(|got| matches!(got, Got::Frame(..))).collect::<Vec<_>>();
            assert!(widths.contains(&Got::Frame(0, 480.)) && widths.contains(&Got::Frame(1, 240.)), "{widths:?}");
            for (window, id, x) in [(first, 0, 100.), (second, 1, 80.)] {
                VisualTestContext::from_window(window, cx).simulate_mouse_move(point(px(100.), px(10.)), None, Default::default());
                assert!(GOT.take().contains(&Got::Move(id, x)), "window {id}");
            }
            scales::loom_host_scale_window(1, 1.);
        });
    }

    #[test]
    fn events_and_frames_belong_to_their_window() {
        two(|cx, first, second| {
            moves(cx, first, 7.);
            moves(cx, second, 9.);
            assert_eq!(GOT.take(), [Got::Shown(0), Got::Move(0, 7.), Got::Shown(1), Got::Move(1, 9.)]);
            draw(cx, first);
            assert_eq!(GOT.take(), [Got::Shown(0), Got::Frame(0, 480.)]);
            assert_eq!(surface::snapshot().width, 480.);
            draw(cx, second);
            assert_eq!(GOT.take(), [Got::Shown(1), Got::Frame(1, 300.)]);
            assert_eq!(surface::snapshot().width, 300.);
        });
    }

    #[test]
    fn only_an_open_window_out_of_sight_is_hidden() {
        two(|cx, first, _| {
            assert_eq!([0, 1, 2].map(|id| loom_window_hidden(id)), [false; 3]);
            OPEN.with_borrow_mut(|open| open[1].visible = false);
            assert_eq!([0, 1, 2].map(|id| loom_window_hidden(id)), [false, true, false]);
            cx.update_window(first, |_, window, _| report(window)).unwrap();
            assert_eq!([0, 1, 2].map(|id| loom_window_hidden(id)), [false, true, false]);
        });
    }

    #[test]
    fn a_photo_does_not_shrink_under_a_window_that_still_shows_it() {
        use media::tests::{Photo, is_reading, kept, leave, paint_scaled, wait_until};
        two(|cx, _, second| {
            let photo = Photo::new("two-windows", 800, 600);
            let id = photo.open();
            loom_host_select_window(0);
            wait_until(|| paint_scaled(id, 100., 1.));
            assert_eq!(kept(id), Some((100, 75)));
            loom_host_select_window(1);
            assert!(paint_scaled(id, 350., 2.));
            wait_until(|| kept(id) == Some((800, 600)));
            loom_host_select_window(0);
            assert!(paint_scaled(id, 100., 1.));
            leave();
            assert!(!is_reading(id));
            cx.update_window(second, |_, window, _| window.remove_window()).unwrap();
            cx.run_until_parked();
            loom_host_select_window(0);
            leave();
            assert!(is_reading(id));
            wait_until(|| !is_reading(id));
            assert_eq!(kept(id), Some((100, 75)));
            media::reset();
        });
    }

    #[test]
    fn text_goes_to_the_field_of_its_window() {
        two(|cx, first, second| {
            loom_host_select_window(0);
            field::loom_host_field(4, c"abc".into(), false, 0, 0, u32::MAX, u32::MAX, 0., 0., 1., 16.);
            cx.update_window(first, |_, window, cx| window::settle(window, cx)).unwrap();
            draw(cx, first);
            draw(cx, second);
            assert!(!field::active());
            GOT.take();
            types(cx, second);
            types(cx, first);
            let texts = GOT.take().into_iter().filter(|got| matches!(got, Got::Text(..))).collect::<Vec<_>>();
            assert_eq!(texts, [Got::Text(1, 0), Got::Text(0, 4)]);
            assert!(field::active());
        });
    }

    #[test]
    fn a_held_key_is_released_in_its_window() {
        two(|cx, first, second| {
            held_keys::loom_host_on_key_up(released);
            let keystroke = Keystroke::parse("w->w").unwrap();
            let down = KeyDownEvent { keystroke: keystroke.clone(), is_held: false, prefer_character_input: false };
            let up = KeyUpEvent { keystroke };
            let mut send = |window: AnyWindowHandle, event| cx.update_window(window, |_, window, cx| window.dispatch_event(event, cx)).unwrap();
            send(first, PlatformInput::KeyDown(down));
            GOT.take();
            send(second, PlatformInput::KeyUp(up.clone()));
            assert_eq!(GOT.take(), [Got::Shown(1)]);
            send(first, PlatformInput::KeyUp(up));
            assert_eq!(GOT.take(), [Got::Shown(0), Got::Up(0)]);
        });
    }

    #[test]
    fn a_field_is_asked_in_its_window_after_another_one_drew() {
        two(|cx, first, second| {
            loom_host_select_window(0);
            field::loom_host_field(4, c"abc".into(), false, 1, 2, 0, 1, 0., 0., 1., 16.);
            cx.update_window(first, |_, window, cx| window::settle(window, cx)).unwrap();
            let asks: [fn(&mut field::Session, &mut Window, &mut App) -> bool; 7] = [
                |field, window, cx| field.accepts_text_input(window, cx),
                |field, window, cx| field.selected_text_range(false, window, cx).is_some_and(|found| found.range == (1..2)),
                |field, window, cx| field.marked_text_range(window, cx) == Some(0..1),
                |field, window, cx| field.text_for_range(0..2, &mut None, window, cx).as_deref() == Some("ab"),
                |field, window, cx| field.text_length_utf16(window, cx) == Some(3),
                |field, window, cx| field.bounds_for_range(0..1, window, cx).is_none() && current() == 0,
                |field, window, cx| field.character_index_for_point(point(px(1.), px(1.)), window, cx).is_none() && current() == 0,
            ];
            for (index, ask) in asks.into_iter().enumerate() {
                draw(cx, second);
                assert_eq!(current(), 1);
                assert!(cx.update_window(first, |_, window, cx| ask(&mut field::Session(4), window, cx)).unwrap(), "{index}");
            }
        });
    }

    #[test]
    fn a_window_closed_before_it_opens_is_reported_and_stays_closed() {
        two(|cx, _, _| {
            loom_host_open_window(7, c"Late".into(), 200., 100.);
            loom_host_close_window(7);
            cx.update(|cx| {
                window::change_windows(cx);
            });
            cx.run_until_parked();
            assert_eq!(GOT.take(), [Got::Closed(7)]);
            assert_eq!(windows().len(), 2);
        });
    }

    #[test]
    fn a_window_that_opens_in_the_turn_the_last_one_closes_takes_its_place() {
        for opens_first in [false, true] {
            two(|cx, _, second| {
                cx.update(|cx| cx.set_quit_mode(gpui::QuitMode::LastWindowClosed));
                cx.update_window(second, |_, window, _| window.remove_window()).unwrap();
                cx.run_until_parked();
                window::loom_host_title(c"Old".into());
                GOT.take();
                if opens_first {
                    loom_host_open_window(7, c"Next".into(), 200., 100.);
                }
                loom_host_close_window(0);
                if !opens_first {
                    loom_host_open_window(7, c"Next".into(), 200., 100.);
                }
                cx.update(window::change_windows);
                cx.run_until_parked();
                assert_eq!(GOT.take()[..2], [Got::Closed(0), Got::Shown(7)]);
                assert_eq!((windows().len(), current(), is_open(7)), (1, 7, true));
                assert!(!window::is_title_asked());
            });
        }
    }

    #[test]
    fn a_window_asked_for_while_the_last_one_closes_is_opened_first() {
        extern "C" fn ask(_: u32) -> bool {
            loom_host_open_window(7, c"Next".into(), 200., 100.);
            true
        }
        two(|cx, first, second| {
            cx.update(|cx| cx.set_quit_mode(gpui::QuitMode::LastWindowClosed));
            cx.update_window(second, |_, window, _| window.remove_window()).unwrap();
            cx.run_until_parked();
            loom_host_on_close(ask);
            assert!(VisualTestContext::from_window(first, cx).simulate_close());
            MAY_CLOSE.set(None);
            cx.update_window(first, |_, window, _| window.remove_window()).unwrap();
            cx.run_until_parked();
            assert!(is_open(7) && !is_open(0));
        });
    }

    fn between_windows(test: impl FnOnce(&mut TestAppContext, u32)) {
        two(|cx, first, second| {
            let kept = window::retain_probe_text();
            loom_host_open_window(7, c"Next".into(), 200., 100.);
            for window in [first, second] {
                cx.update_window(window, |_, window, _| window.remove_window()).unwrap();
                cx.run_until_parked();
            }
            assert_eq!((surface::live(), text::count()), (0, 1));
            test(cx, kept);
            assert_eq!((surface::live(), text::count()), (0, 0));
        });
    }

    #[test]
    fn a_window_that_opens_while_the_last_one_closes_still_has_its_texts() {
        between_windows(|cx, kept| {
            assert_eq!(asked().len(), 1);
            let next: AnyWindowHandle = cx.open_window(size(px(200.), px(100.)), |window, cx| window::pane_view(7, window, cx)).into();
            cx.run_until_parked();
            assert!(text::block(kept).is_some());
            cx.update_window(next, |_, window, _| window.remove_window()).unwrap();
            cx.run_until_parked();
        });
    }

    #[test]
    fn texts_go_when_the_window_they_wait_for_never_opens() {
        between_windows(|_, _| {
            assert_eq!(asked().len(), 1);
            assert_eq!(text::count(), 1);
            failed(7);
        });
        between_windows(|_, _| {
            loom_host_close_window(7);
            assert!(asked().is_empty());
        });
    }

    #[test]
    fn a_text_that_the_app_takes_back_between_two_windows_is_gone() {
        between_windows(|_, kept| {
            text::loom_text_free(kept);
            assert!(text::block(kept).is_none());
            failed(7);
        });
    }

    #[test]
    fn a_protected_window_that_closes_keeps_a_request_that_waits() {
        two(|cx, _, second| {
            loom_host_select_window(1);
            assert!(shield(true));
            loom_host_select_window(0);
            window::loom_host_shield(true);
            cx.update_window(second, |_, window, _| window.remove_window()).unwrap();
            assert!(window::is_shield_asked());
            cx.run_until_parked();
        });
    }

    #[test]
    fn a_window_closed_while_it_opens_closes_once_it_is_open() {
        two(|cx, _, _| {
            loom_host_open_window(7, c"Late".into(), 200., 100.);
            asked();
            loom_host_close_window(7);
            cx.update(close_asked);
            assert!(GOT.take().is_empty());
            let late: AnyWindowHandle = cx.open_window(size(px(200.), px(100.)), |window, cx| window::pane_view(7, window, cx)).into();
            assert!(is_open(7));
            cx.update(close_asked);
            cx.run_until_parked();
            assert!(GOT.take().contains(&Got::Closed(7)));
            assert!(!is_open(7) && !windows().contains(&late));
        });
    }

    #[test]
    fn a_window_closed_right_after_it_was_asked_for_leaves_nothing() {
        two(|cx, _, _| {
            loom_host_open_window(7, c"Late".into(), 200., 100.);
            cx.update(window::open_asked);
            loom_host_close_window(7);
            cx.update(close_asked);
            cx.run_until_parked();
            assert_eq!(GOT.take().iter().filter(|got| **got == Got::Closed(7)).count(), 1);
            assert_eq!(windows().len(), 2);
            assert!(OPENING.with_borrow(Vec::is_empty) && CLOSING.with_borrow(Vec::is_empty));
        });
    }

    #[cfg(not(target_os = "macos"))]
    #[test]
    fn a_new_window_opens_on_the_screen_of_the_front_window() {
        two(|cx, first, second| {
            let screens = [DisplayId::new(1), DisplayId::new(2)];
            cx.platform().simulate_display_added(screens[1], None);
            cx.platform().window(second).unwrap().simulate_move_to_display(screens[1]);
            for (front, screen) in [(second, screens[1]), (first, screens[0])] {
                cx.update_window(front, |_, window, _| window.activate_window()).unwrap();
                cx.run_until_parked();
                loom_host_open_window(7, c"Late".into(), 200., 100.);
                cx.update(window::open_asked);
                cx.run_until_parked();
                let late = OPEN.with_borrow(|open| open.iter().find(|pane| pane.id == 7).map(|pane| pane.window)).unwrap();
                let shown = cx.update_window(late, |_, window, cx| window.display(cx).map(|shown| shown.id())).unwrap();
                assert_eq!(shown, Some(screen));
                loom_host_close_window(7);
                cx.update(close_asked);
                cx.run_until_parked();
            }
        });
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn only_the_front_window_names_the_main_screen() {
        use super::super::monitors::{self, LoomArea};
        two(|cx, first, second| {
            let screens = [DisplayId::new(1), DisplayId::new(2)];
            cx.platform().simulate_display_added(screens[1], None);
            let screen = LoomArea::from(cx.update_window(first, |_, window, cx| window.display(cx).unwrap().bounds()).unwrap());
            let named = || std::mem::take(&mut *monitors::FRONT.lock().unwrap());
            for (front, other) in [(first, second), (second, first)] {
                cx.update_window(front, |_, window, _| window.activate_window()).unwrap();
                cx.run_until_parked();
                assert_eq!(monitors::loom_monitors_front(), screen);
                named();
                for to in [screens[1], screens[0]] {
                    for (moved, expected) in [(other, LoomArea::default()), (front, screen)] {
                        cx.platform().window(moved).unwrap().simulate_move_to_display(to);
                        cx.run_until_parked();
                        assert_eq!(named(), expected);
                    }
                }
            }
        });
    }

    #[test]
    fn a_window_that_fails_to_open_is_reported() {
        two(|_, _, _| {
            loom_host_open_window(7, c"Late".into(), 200., 100.);
            asked();
            loom_host_close_window(7);
            failed(7);
            assert_eq!(GOT.take(), [Got::Closed(7)]);
            assert!(OPENING.with_borrow(Vec::is_empty) && CLOSING.with_borrow(Vec::is_empty));
        });
    }

    #[test]
    fn a_request_for_another_window_is_settled_there() {
        two(|cx, first, second| {
            ASKS.set(Some(1));
            moves(cx, first, 7.);
            cx.run_until_parked();
            assert!(KEPT.with_borrow(|kept| kept.values().all(|kept| !kept.window.waits())));
            assert_eq!(current(), 1);
            cx.update_window(second, |_, window, cx| window.run_next_frame_callbacks(cx)).unwrap();
            assert!(GOT.take().contains(&Got::Frame(1, 300.)));
        });
    }

    #[test]
    fn a_request_made_outside_an_event_is_noticed_in_any_open_window() {
        two(|cx, first, _| {
            cx.run_until_parked();
            cx.update_window(first, |_, window, cx| window::settle(window, cx)).unwrap();
            assert!(!loom_host_asks());
            for id in [0, 1] {
                let old = loom_host_select_window(id);
                window::loom_host_redraw();
                loom_host_select_window(old);
                assert!(loom_host_asks());
                cx.update_window(first, |_, window, cx| window::settle(window, cx)).unwrap();
                cx.run_until_parked();
            }
            assert!(!loom_host_asks());
        });
    }

    #[test]
    fn a_change_before_the_drawing_reaches_the_other_window() {
        two(|cx, first, second| {
            STEPS.set(true);
            draw(cx, second);
            STEPS.set(false);
            GOT.take();
            cx.update_window(first, |_, window, cx| window.run_next_frame_callbacks(cx)).unwrap();
            assert!(GOT.take().contains(&Got::Frame(0, 480.)));
        });
    }

    #[test]
    fn closing_a_window_leaves_the_other_as_it_was() {
        two(|cx, first, second| {
            moves(cx, second, 9.);
            GOT.take();
            cx.update_window(second, |_, window, _| window.remove_window()).unwrap();
            cx.run_until_parked();
            assert_eq!(GOT.take(), [Got::Shown(0), Got::Closed(1)]);
            assert_eq!((surface::live(), current(), is_open(1)), (1, 0, false));
            assert_eq!(surface::snapshot().width, 480.);
            draw(cx, first);
            assert_eq!(GOT.take(), [Got::Frame(0, 480.)]);
        });
    }

    #[test]
    fn the_first_window_can_close_before_the_second() {
        two(|cx, first, second| {
            moves(cx, first, 9.);
            GOT.take();
            cx.update_window(first, |_, window, _| window.remove_window()).unwrap();
            cx.run_until_parked();
            assert_eq!(GOT.take(), [Got::Shown(1), Got::Closed(0)]);
            draw(cx, second);
            assert_eq!(GOT.take(), [Got::Frame(1, 300.)]);
        });
    }

    #[test]
    fn one_protected_window_shields_the_program_until_it_closes() {
        two(|cx, _, second| {
            loom_host_select_window(1);
            assert!(shield(true));
            loom_host_select_window(0);
            assert!(shield(false));
            cx.update_window(second, |_, window, _| window.remove_window()).unwrap();
            cx.run_until_parked();
            assert!(!shield(false));
        });
    }

    #[test]
    fn a_protected_window_that_closes_leaves_the_shield_to_the_other() {
        two(|cx, _, second| {
            loom_host_select_window(1);
            assert!(shield(true));
            loom_host_select_window(0);
            assert!(shield(true));
            cx.update_window(second, |_, window, _| window.remove_window()).unwrap();
            cx.run_until_parked();
            assert!(OPEN.with_borrow(|open| open.iter().any(|pane| pane.shielded)));
        });
    }

    #[test]
    fn a_window_and_a_pop_up_opened_under_the_shield_raise_it_again() {
        use crate::desktop::shield::tests::is_raised_again;
        two(|cx, _, _| {
            assert!(!is_raised_again(|| cx.update(window::open_asked)));
            for (id, floats) in [(7, false), (8, true)] {
                loom_host_open_window(id, c"Late".into(), 200., 100.);
                place::loom_host_place_window(id, place::LoomWindowPlace { state: 0, x: 10., y: 10., width: 200., height: 100. });
                if floats {
                    place::loom_host_float_window(id);
                }
                assert!(is_raised_again(|| {
                    cx.update(window::open_asked);
                    cx.run_until_parked();
                }));
            }
            assert_eq!(windows().len(), 4);
        });
    }

    #[test]
    fn a_window_redrawn_alone_leaves_the_others() {
        two(|_, _, _| {
            let waiting = || KEPT.with_borrow(|kept| kept.values().any(|kept| kept.window.waits()));
            for (front, other) in [(0, 1), (1, 0)] {
                loom_host_select_window(front);
                loom_host_redraw_window(front);
                loom_host_redraw_window(99);
                share_requests();
                assert!(!waiting());
                loom_host_redraw_window(other);
                assert!(waiting());
                KEPT.take();
                window::loom_host_redraw();
                loom_host_select_window(other);
                loom_host_select_window(front);
                share_requests();
                assert!(waiting());
                window::swap(&mut window::Kept::default());
                KEPT.take();
            }
        });
    }

    #[test]
    fn a_window_asks_before_it_closes() {
        extern "C" fn ask(id: u32) -> bool {
            id != 1
        }
        two(|cx, first, second| {
            assert!(may_close(1));
            loom_host_on_close(ask);
            for (window, closes) in [(first, true), (second, false)] {
                assert_eq!(VisualTestContext::from_window(window, cx).simulate_close(), closes);
            }
            MAY_CLOSE.set(None);
        });
    }

    #[test]
    fn one_accessible_window_stays_active_while_both_draw() {
        #[cfg(target_os = "windows")]
        use std::sync::atomic::{AtomicUsize, Ordering};

        #[cfg(target_os = "windows")]
        static CHANGES: AtomicUsize = AtomicUsize::new(0);

        #[cfg(target_os = "windows")]
        extern "C" fn on_change() {
            CHANGES.fetch_add(1, Ordering::SeqCst);
        }

        two(|cx, first, second| {
            assert!(!access::is_active());
            #[cfg(target_os = "windows")]
            {
                CHANGES.store(0, Ordering::SeqCst);
                assert!(super::super::assistive::loom_assistive_observe(on_change));
            }
            let first_view = VisualTestContext::from_window(first, cx);
            first_view.simulate_accessibility_activation();

            draw(cx, first);
            assert!(access::is_active());
            #[cfg(target_os = "windows")]
            assert_eq!(CHANGES.load(Ordering::SeqCst), 1);

            draw(cx, second);
            assert!(access::is_active());
            #[cfg(target_os = "windows")]
            assert_eq!(CHANGES.load(Ordering::SeqCst), 1);

            draw(cx, first);
            draw(cx, second);
            assert!(access::is_active());
            #[cfg(target_os = "windows")]
            assert_eq!(CHANGES.load(Ordering::SeqCst), 1);

            cx.update_window(second, |_, window, _| window.remove_window()).unwrap();
            cx.run_until_parked();
            assert!(access::is_active());
            #[cfg(target_os = "windows")]
            assert_eq!(CHANGES.load(Ordering::SeqCst), 1);

            cx.update_window(first, |_, window, _| window.remove_window()).unwrap();
            cx.run_until_parked();
            assert!(!access::is_active());
            #[cfg(target_os = "windows")]
            {
                assert_eq!(CHANGES.load(Ordering::SeqCst), 2);
                super::super::assistive::loom_assistive_stop();
            }
        });
        assert!(!access::is_active());
    }

    #[test]
    fn closing_the_only_accessible_window_clears_activity_while_another_stays_open() {
        #[cfg(target_os = "windows")]
        use std::sync::atomic::{AtomicUsize, Ordering};

        #[cfg(target_os = "windows")]
        static CHANGES: AtomicUsize = AtomicUsize::new(0);

        #[cfg(target_os = "windows")]
        extern "C" fn on_change() {
            CHANGES.fetch_add(1, Ordering::SeqCst);
        }

        two(|cx, first, second| {
            #[cfg(target_os = "windows")]
            {
                CHANGES.store(0, Ordering::SeqCst);
                assert!(super::super::assistive::loom_assistive_observe(on_change));
            }
            let first_view = VisualTestContext::from_window(first, cx);
            first_view.simulate_accessibility_activation();

            draw(cx, first);
            draw(cx, second);
            assert!(access::is_active());
            #[cfg(target_os = "windows")]
            assert_eq!(CHANGES.load(Ordering::SeqCst), 1);

            cx.update_window(first, |_, window, _| window.remove_window()).unwrap();
            cx.run_until_parked();
            assert!(!access::is_active());
            #[cfg(target_os = "windows")]
            assert_eq!(CHANGES.load(Ordering::SeqCst), 2);

            draw(cx, second);
            assert!(!access::is_active());
            #[cfg(target_os = "windows")]
            {
                assert_eq!(CHANGES.load(Ordering::SeqCst), 2);
                super::super::assistive::loom_assistive_stop();
            }
        });
        assert!(!access::is_active());
    }
}
