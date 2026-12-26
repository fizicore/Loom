use clipboard_win::{formats::CF_HDROP, raw};
use gpui::{ClipboardEntry, ClipboardItem};
use safer_ffi::prelude::*;
use std::{cell::RefCell, os::windows::ffi::OsStrExt, path::PathBuf};

thread_local! {
    static WRITTEN_FILES: RefCell<Option<Vec<u8>>> = const { RefCell::new(None) };
}

pub fn offers_files_without_paths() -> bool {
    let offers = |name| raw::register_format(name).is_some_and(|id| raw::is_format_avail(id.get()));
    !raw::is_format_avail(CF_HDROP) && offers("FileGroupDescriptorW") && offers("FileContents")
}

pub fn paste_written_files(item: &ClipboardItem, paste: impl FnOnce()) {
    let files = item.entries().iter().find_map(|entry| match entry {
        ClipboardEntry::ExternalPaths(files) => Some(path_list(files.paths())),
        _ => None,
    });
    WRITTEN_FILES.set(files);
    paste();
    WRITTEN_FILES.take();
}

fn path_list(paths: &[PathBuf]) -> Vec<u8> {
    let header = [20u32, 0, 0, 0, 1].into_iter().flat_map(u32::to_le_bytes);
    let names = paths.iter().flat_map(|path| path.as_os_str().encode_wide().chain([0])).chain([0]);
    header.chain(names.flat_map(u16::to_le_bytes)).collect()
}

fn written_files<T>(format: u32, read: impl FnOnce(&[u8]) -> T) -> Option<T> {
    let is_wanted = format == CF_HDROP && offers_files_without_paths();
    WRITTEN_FILES.with_borrow(|files| files.as_deref().filter(|_| is_wanted).map(read))
}

#[ffi_export]
pub fn loom_clipboard_size(format: u32) -> usize {
    Some(format)
        .filter(|id| raw::is_format_avail(*id))
        .and_then(raw::size)
        .map(|n| n.get())
        .or_else(|| written_files(format, <[u8]>::len))
        .unwrap_or(0)
}

#[ffi_export]
pub fn loom_clipboard_read(format: u32, size: usize, mut bytes: c_slice::Mut<'_, u8>) -> bool {
    let written = written_files(format, |files| {
        let wanted = files.get(..bytes.len()).filter(|wanted| files.len() == size && !wanted.is_empty());
        wanted.map(|wanted| bytes.copy_from_slice(wanted)).is_some()
    });
    if let Some(fits) = written {
        return fits;
    }
    !bytes.is_empty()
        && bytes.len() <= size
        && loom_clipboard_size(format) == size
        && raw::get(format, &mut bytes).ok() == Some(bytes.len())
}

#[ffi_export]
pub fn loom_clipboard_write(format: u32, bytes: c_slice::Ref<'_, u8>) -> bool {
    !bytes.is_empty() && raw::set_without_clear(format, &bytes).is_ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use gpui::ExternalPaths;

    #[test]
    fn a_path_list_is_read_like_copied_files() {
        let list = path_list(&[r"C:\Temp\ё.pdf".into(), r"C:\b".into()]);
        let (header, names) = list.split_at(20);
        assert_eq!(header, [[20, 0, 0, 0], [0; 4], [0; 4], [0; 4], [1, 0, 0, 0]].concat());
        let names: Vec<u16> = names.as_chunks().0.iter().map(|unit| u16::from_le_bytes(*unit)).collect();
        assert_eq!(String::from_utf16(&names).unwrap(), "C:\\Temp\\ё.pdf\0C:\\b\0\0");
    }

    #[test]
    fn written_files_are_there_only_during_their_paste() {
        let files = ExternalPaths(vec![PathBuf::from(r"C:\Temp\a.pdf")].into());
        let item = ClipboardItem { entries: vec![ClipboardEntry::ExternalPaths(files.clone())] };
        let written = || WRITTEN_FILES.with_borrow(Clone::clone);
        paste_written_files(&item, || assert_eq!(written(), Some(path_list(files.paths()))));
        assert_eq!(written(), None);
        paste_written_files(&ClipboardItem::new_string("a mail".into()), || assert_eq!(written(), None));
    }
}
