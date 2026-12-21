//! Exact C ABI for Sunbird's native plugin interface (`crates/runtime/src/native.rs`).

use std::ffi::c_void;
use std::sync::atomic::{AtomicPtr, Ordering};

/// ABI version expected from Sunbird (`crates/runtime/src/native.rs::ABI_VERSION`).
pub const ABI_VERSION: u32 = 1;

pub const LOG_ERROR: u32 = 0;
pub const LOG_WARN: u32 = 1;
pub const LOG_INFO: u32 = 2;
pub const LOG_DEBUG: u32 = 3;

pub type Reply = unsafe extern "C" fn(slot: *mut c_void, bytes: *const u8, len: usize);
pub type DrawCallback = unsafe extern "C" fn(renderer: usize, entering: i32);

#[repr(C)]
#[derive(Clone, Copy)]
pub struct SunbirdApi {
    pub version: u32,
    pub context: usize,
    pub log: unsafe extern "C" fn(context: usize, level: u32, text: *const u8, len: usize),
    pub hook: unsafe extern "C" fn(
        context: usize,
        target: *mut c_void,
        detour: *mut c_void,
        original: *mut *mut c_void,
    ) -> i32,
    pub unhook: unsafe extern "C" fn(context: usize, target: *mut c_void) -> i32,
    pub query: unsafe extern "C" fn(
        context: usize,
        what: *const u8,
        len: usize,
        reply: Reply,
        slot: *mut c_void,
    ) -> i32,
    pub observe_draw: unsafe extern "C" fn(context: usize, callback: Option<DrawCallback>) -> i32,
    pub redraw: unsafe extern "C" fn(context: usize),
    pub index: unsafe extern "C" fn(context: usize) -> *const c_void,
    pub cached: unsafe extern "C" fn(
        context: usize,
        name: *const u8,
        len: usize,
        reply: Reply,
        slot: *mut c_void,
    ) -> i32,
    pub cache: unsafe extern "C" fn(
        context: usize,
        name: *const u8,
        len: usize,
        value: *const u8,
        value_len: usize,
    ) -> i32,
    pub keep_frames: unsafe extern "C" fn(context: usize, on: i32) -> i32,
    pub present_again: unsafe extern "C" fn(context: usize, pace_with_display: i32),
    pub backdrop: unsafe extern "C" fn(
        context: usize,
        drawing: i32,
        reason: *const u8,
        len: usize,
    ) -> i32,
}

// SAFETY: SunbirdApi is a table of function pointers and an opaque context handle
// valid for the lifetime of the library while loaded.
unsafe impl Send for SunbirdApi {}
unsafe impl Sync for SunbirdApi {}

impl SunbirdApi {
    pub fn log_msg(&self, level: u32, msg: &str) {
        unsafe {
            (self.log)(self.context, level, msg.as_ptr(), msg.len());
        }
    }

    pub fn error(&self, msg: &str) {
        self.log_msg(LOG_ERROR, msg);
    }

    pub fn warn(&self, msg: &str) {
        self.log_msg(LOG_WARN, msg);
    }

    pub fn info(&self, msg: &str) {
        self.log_msg(LOG_INFO, msg);
    }

    pub fn debug(&self, msg: &str) {
        self.log_msg(LOG_DEBUG, msg);
    }

    /// Reads a cached JSON string saved under `name` for this host binary + library build.
    pub fn get_cached(&self, name: &str) -> Option<String> {
        unsafe extern "C" fn collect(slot: *mut c_void, bytes: *const u8, len: usize) {
            if slot.is_null() || bytes.is_null() || len == 0 {
                return;
            }
            let out = unsafe { &mut *slot.cast::<Vec<u8>>() };
            let slice = unsafe { std::slice::from_raw_parts(bytes, len) };
            out.extend_from_slice(slice);
        }

        let mut buf = Vec::<u8>::new();
        let rc = unsafe {
            (self.cached)(
                self.context,
                name.as_ptr(),
                name.len(),
                collect,
                (&raw mut buf).cast(),
            )
        };
        if rc != 0 || buf.is_empty() {
            return None;
        }
        String::from_utf8(buf).ok()
    }

    /// Saves a JSON string under `name` for future starts on this host binary.
    pub fn set_cached(&self, name: &str, json: &str) {
        unsafe {
            (self.cache)(
                self.context,
                name.as_ptr(),
                name.len(),
                json.as_ptr(),
                json.len(),
            );
        }
    }

    /// Installs an inline hook via Sunbird's ShadowHook, populating `original_slot`
    /// atomically before the jump is written into `target`.
    pub unsafe fn install_hook(
        &self,
        target: usize,
        detour: usize,
        original_slot: &AtomicPtr<c_void>,
    ) -> Result<(), i32> {
        let rc = unsafe {
            (self.hook)(
                self.context,
                target as *mut c_void,
                detour as *mut c_void,
                original_slot.as_ptr(),
            )
        };
        if rc == 0 && !original_slot.load(Ordering::Acquire).is_null() {
            Ok(())
        } else {
            Err(rc)
        }
    }

    /// Removes an inline hook previously installed on `target`.
    pub unsafe fn remove_hook(&self, target: usize) -> Result<(), i32> {
        let rc = unsafe { (self.unhook)(self.context, target as *mut c_void) };
        if rc == 0 { Ok(()) } else { Err(rc) }
    }
}
