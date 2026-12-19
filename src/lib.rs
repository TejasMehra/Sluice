//! Immutable pages of PostgreSQL text. One 32-bit end offset per cell.
//! The high bit denotes SQL NULL. Page size stays below 2 GiB.
use std::ffi::{c_char, c_int, c_void};
use std::{ptr, slice};

const NULL: u32 = 1 << 31;
#[derive(Default)]
struct Page {
    ends: Vec<u32>,
    bytes: Vec<u8>,
}

impl Page {
    fn push(&mut self, value: Option<&[u8]>) {
        self.bytes.extend_from_slice(value.unwrap_or_default());
        self.ends
            .push(self.bytes.len() as u32 | if value.is_none() { NULL } else { 0 });
    }
    fn get(&self, cell: usize) -> Option<&[u8]> {
        let end = *self.ends.get(cell)?;
        if end & NULL != 0 {
            return None;
        }
        let start = if cell == 0 {
            0
        } else {
            self.ends[cell - 1] & !NULL
        };
        Some(&self.bytes[start as usize..end as usize])
    }
    fn size(&self) -> usize {
        self.bytes.len() + 4 * self.ends.len()
    }
}
unsafe extern "C" {
    fn PQgetlength(result: *const c_void, row: c_int, col: c_int) -> c_int;
    fn PQgetvalue(result: *const c_void, row: c_int, col: c_int) -> *const c_char;
    fn PQgetisnull(result: *const c_void, row: c_int, col: c_int) -> c_int;
    fn PQnfields(result: *const c_void) -> c_int;
    fn PQntuples(result: *const c_void) -> c_int;
}

// Private C ABI. Caller supplies a live PGresult and two writable outputs.
// Only complete rows are published, even at the payload limit.
#[unsafe(no_mangle)]
unsafe extern "C" fn sl_pack(
    result: *const c_void,
    limit: usize,
    max_rows: usize,
    used: *mut usize,
    count: *mut usize,
) -> *mut Page {
    let mut page = Page::default();
    let limit = limit.min(NULL as usize - 1);
    unsafe {
        let cols = PQnfields(result);
        let rows = (PQntuples(result) as usize).min(max_rows);
        *count = 0;
        page.ends.reserve((cols as usize * rows).min(limit / 4));
        for r in 0..rows {
            let prior = (page.ends.len(), page.bytes.len());
            for c in 0..cols {
                let n = PQgetlength(result, r as i32, c) as usize;
                if page.size() + 4 + n > limit {
                    page.ends.truncate(prior.0);
                    page.bytes.truncate(prior.1);
                    *used = page.size();
                    return Box::into_raw(Box::new(page));
                }
                if n == 0 && PQgetisnull(result, r as i32, c) != 0 {
                    page.push(None)
                } else {
                    page.push(Some(slice::from_raw_parts(
                        PQgetvalue(result, r as i32, c).cast(),
                        n,
                    )))
                }
            }
            *count += 1;
        }
        *used = page.size();
    }
    Box::into_raw(Box::new(page))
}

// A borrowed slice remains valid while the Swift owner holds its Page.
#[unsafe(no_mangle)]
unsafe extern "C" fn sl_cell(page: &Page, cell: usize, len: &mut usize) -> *const u8 {
    match page.get(cell) {
        None => ptr::null(),
        Some(bytes) => {
            *len = bytes.len();
            bytes.as_ptr()
        }
    }
}
#[unsafe(no_mangle)]
unsafe extern "C" fn sl_free(page: *mut Page) {
    unsafe { drop(Box::from_raw(page)) }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn preserves_boundaries() {
        let mut p = Page::default();
        let values = [None, Some(""), Some("नदी"), None, Some("🦀"), Some("a\nb")];
        for v in values {
            p.push(v.map(str::as_bytes))
        }
        for (i, v) in values.iter().enumerate().rev() {
            assert_eq!(p.get(i), v.map(str::as_bytes))
        }
        assert_eq!(p.get(values.len()), None);
    }
}
