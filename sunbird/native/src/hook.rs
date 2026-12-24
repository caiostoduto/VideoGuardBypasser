//! Detour for Discord Phoenix's `SelectProtocol` UDP payload builder.
//!
//! Signature of the hooked function in `libdiscord/crates/voice/src/protocol.rs`:
//!   `fn(address: &str, port: u16, mode: &str, ...) -> serde_json::Value`
//!
//! The naked trampoline saves all argument registers and `sret`, lets Rust
//! rewrite `(address.ptr, address.len, port)` into a thread-local buffer,
//! restores every other register and the exact caller stack frame, and
//! tail-jumps directly to the original trampoline. This preserves any number
//! of trailing register or stack arguments (`codecs`, `rtc_connection_id`,
//! `experiments`, etc.) untouched.

use std::cell::RefCell;
use std::ffi::c_void;
use std::net::Ipv4Addr;
use std::panic::{self, AssertUnwindSafe};
use std::slice;
use std::sync::atomic::{AtomicBool, AtomicPtr, AtomicU64, Ordering};
use std::sync::{Mutex, RwLock};

use crate::config::Config;
use crate::locate::SelectProtocolUdp;
use crate::sunbird_api::SunbirdApi;

static API: RwLock<Option<SunbirdApi>> = RwLock::new(None);
static ORIGINAL: AtomicPtr<c_void> = AtomicPtr::new(std::ptr::null_mut());
static LAYOUT: RwLock<Option<SelectProtocolUdp>> = RwLock::new(None);
static CONFIG: RwLock<Option<Config>> = RwLock::new(None);
static LAST_ERROR: Mutex<Option<String>> = Mutex::new(None);
static REWRITE_COUNT: AtomicU64 = AtomicU64::new(0);
static ACTIVE_FLAG: AtomicBool = AtomicBool::new(false);

thread_local! {
    /// Holds the spoofed IPv4 ASCII string (max 15 bytes) while `original` runs.
    static SPOOF_IP_BUF: RefCell<[u8; 16]> = const { RefCell::new([0u8; 16]) };
}

#[repr(C)]
struct RewriteIo {
    ptr: usize,
    len: usize,
    port: usize,
}

pub fn set_api(api: SunbirdApi) {
    if let Ok(mut guard) = API.write() {
        *guard = Some(api);
    }
}

fn get_api() -> Option<SunbirdApi> {
    API.read().ok().and_then(|g| *g)
}

pub fn set_config(cfg: Config) {
    if let Ok(mut guard) = CONFIG.write() {
        *guard = Some(cfg);
    }
}

/// Drops the active config, so nothing is rewritten until `set_config` runs.
pub fn clear_config() {
    if let Ok(mut guard) = CONFIG.write() {
        *guard = None;
    }
}

pub fn set_error(msg: impl Into<String>) {
    if let Ok(mut guard) = LAST_ERROR.lock() {
        *guard = Some(msg.into());
    }
}

pub fn clear_state() {
    // Disable rewriting immediately, but intentionally keep `ORIGINAL` intact:
    // Sunbird invokes `sunbird_native_unload()` *before* detaching hooks, so any
    // concurrent thread entering `detour_trampoline` during teardown must still
    // tail-jump to the valid original trampoline rather than null.
    ACTIVE_FLAG.store(false, Ordering::Release);
    if let Ok(mut guard) = LAYOUT.write() {
        *guard = None;
    }
    if let Ok(mut guard) = API.write() {
        *guard = None;
    }
}

/// Actively removes the installed inline hook via `SunbirdApi::unhook` and clears state.
/// Returns `Ok(true)` if a hook was removed, `Ok(false)` if none was installed.
pub fn unhook_active() -> Result<bool, String> {
    ACTIVE_FLAG.store(false, Ordering::Release);
    let layout = LAYOUT.read().ok().and_then(|g| *g);
    let api = get_api();

    let result = match (api, layout) {
        (Some(api), Some(layout)) => unsafe { api.remove_hook(layout.builder) }
            .map(|()| true)
            .map_err(|rc| format!("SunbirdApi::unhook failed with code {rc}")),
        _ => Ok(false),
    };

    clear_state();
    result
}

pub fn status_json() -> String {
    let hooked = ACTIVE_FLAG.load(Ordering::Acquire);
    let rewrites = REWRITE_COUNT.load(Ordering::Relaxed);
    let config_valid = CONFIG
        .read()
        .ok()
        .and_then(|g| g.as_ref().map(|c| c.total_addresses > 0 && c.ports.is_some()))
        .unwrap_or(false);
    let error = LAST_ERROR.lock().ok().and_then(|g| g.clone());
    let layout = LAYOUT.read().ok().and_then(|g| *g);

    serde_json::json!({
        "hooked": hooked,
        "rewrites": rewrites,
        "configValid": config_valid,
        "layout": layout,
        "error": error,
    })
    .to_string()
}

/// Installs the inline detour on `layout.builder` via Sunbird's ShadowHook.
pub fn install(api: &SunbirdApi, layout: SelectProtocolUdp) -> Result<(), String> {
    let detour_addr = detour_trampoline as *const () as usize;
    unsafe { api.install_hook(layout.builder, detour_addr, &ORIGINAL) }
        .map_err(|rc| format!("SunbirdApi::hook failed with code {rc}"))?;

    if let Ok(mut guard) = LAYOUT.write() {
        *guard = Some(layout);
    }
    ACTIVE_FLAG.store(true, Ordering::Release);
    if let Ok(mut guard) = LAST_ERROR.lock() {
        *guard = None;
    }
    Ok(())
}

/// Called by `detour_trampoline` to inspect and optionally rewrite `(ptr, len, port)`.
/// Always returns the original trampoline address to tail-jump to.
extern "C" fn rewrite_udp_args(io: *mut RewriteIo) -> usize {
    let orig = ORIGINAL.load(Ordering::Acquire) as usize;
    if io.is_null() {
        return orig;
    }

    let _ = panic::catch_unwind(AssertUnwindSafe(|| unsafe {
        try_rewrite(&mut *io);
    }));

    orig
}

unsafe fn try_rewrite(io: &mut RewriteIo) {
    if !ACTIVE_FLAG.load(Ordering::Acquire) {
        return;
    }
    if io.ptr == 0 || !(7..=15).contains(&io.len) {
        return;
    }
    let orig_port = (io.port & 0xFFFF) as u16;
    if orig_port == 0 {
        return;
    }

    let orig_bytes = unsafe { slice::from_raw_parts(io.ptr as *const u8, io.len) };
    let Ok(orig_str) = std::str::from_utf8(orig_bytes) else {
        return;
    };
    if orig_str.parse::<Ipv4Addr>().is_err() {
        return;
    }

    let Some((spoof_ip, spoof_port)) = CONFIG
        .read()
        .ok()
        .and_then(|g| g.as_ref().and_then(Config::random_endpoint))
    else {
        return;
    };

    let bytes = spoof_ip.as_bytes();
    if bytes.len() > 16 {
        return;
    }

    let new_ptr = SPOOF_IP_BUF.with(|cell| {
        let mut buf = cell.borrow_mut();
        buf[..bytes.len()].copy_from_slice(bytes);
        buf.as_ptr() as usize
    });

    io.ptr = new_ptr;
    io.len = bytes.len();
    io.port = usize::from(spoof_port);

    REWRITE_COUNT.fetch_add(1, Ordering::Relaxed);
    // Never log the original endpoint: it is the user's real public IP, and
    // users paste these logs into bug reports.
    if let Some(api) = get_api() {
        api.info(&format!(
            "SelectProtocol UDP rewritten to {spoof_ip}:{spoof_port}"
        ));
    }
}

#[cfg(target_arch = "aarch64")]
#[unsafe(naked)]
unsafe extern "C" fn detour_trampoline() {
    std::arch::naked_asm!(
        "sub sp, sp, #96",
        "stp x29, x30, [sp, #0]",
        "stp x0,  x1,  [sp, #16]",
        "stp x2,  x3,  [sp, #32]",
        "stp x4,  x5,  [sp, #48]",
        "stp x6,  x7,  [sp, #64]",
        "stp x8,  xzr, [sp, #80]",
        "add x0,  sp,  #16",
        "bl  {rewrite}",
        "mov x16, x0",
        "ldp x8,  xzr, [sp, #80]",
        "ldp x6,  x7,  [sp, #64]",
        "ldp x4,  x5,  [sp, #48]",
        "ldp x2,  x3,  [sp, #32]",
        "ldp x0,  x1,  [sp, #16]",
        "ldp x29, x30, [sp, #0]",
        "add sp,  sp,  #96",
        "br  x16",
        rewrite = sym rewrite_udp_args,
    );
}

#[cfg(all(target_arch = "x86_64", not(windows)))]
#[unsafe(naked)]
unsafe extern "C" fn detour_trampoline() {
    // SysV x86-64: rdi = sret, rsi = addr.ptr, rdx = addr.len, rcx = port, r8/r9 = mode.
    // On entry rsp % 16 == 8; sub rsp, 56 makes rsp % 16 == 0 before `call`.
    std::arch::naked_asm!(
        "sub rsp, 56",
        "mov [rsp + 0],  rdi",
        "mov [rsp + 8],  rsi",
        "mov [rsp + 16], rdx",
        "mov [rsp + 24], rcx",
        "mov [rsp + 32], r8",
        "mov [rsp + 40], r9",
        "lea rdi, [rsp + 8]",
        "call {rewrite}",
        "mov r11, rax",
        "mov r9,  [rsp + 40]",
        "mov r8,  [rsp + 32]",
        "mov rcx, [rsp + 24]",
        "mov rdx, [rsp + 16]",
        "mov rsi, [rsp + 8]",
        "mov rdi, [rsp + 0]",
        "add rsp, 56",
        "jmp r11",
        rewrite = sym rewrite_udp_args,
    );
}

#[cfg(all(target_arch = "x86_64", windows))]
#[unsafe(naked)]
unsafe extern "C" fn detour_trampoline() {
    // Win64: rcx = sret, rdx = addr.ptr, r8 = addr.len, r9 = port.
    // Allocate 32 bytes shadow space + 32 bytes saved regs + 8 alignment = 72 bytes.
    std::arch::naked_asm!(
        "sub rsp, 72",
        "mov [rsp + 32], rcx",
        "mov [rsp + 40], rdx",
        "mov [rsp + 48], r8",
        "mov [rsp + 56], r9",
        "lea rcx, [rsp + 40]",
        "call {rewrite}",
        "mov r11, rax",
        "mov r9,  [rsp + 56]",
        "mov r8,  [rsp + 48]",
        "mov rdx, [rsp + 40]",
        "mov rcx, [rsp + 32]",
        "add rsp, 72",
        "jmp r11",
        rewrite = sym rewrite_udp_args,
    );
}

#[cfg(test)]
mod tests {
    use super::*;

    static TEST_LOCK: Mutex<()> = Mutex::new(());

    fn make_io(ip: &str, port: u16) -> RewriteIo {
        RewriteIo {
            ptr: ip.as_ptr() as usize,
            len: ip.len(),
            port: usize::from(port),
        }
    }

    #[test]
    fn try_rewrite_rewrites_valid_ipv4_when_active() {
        let _guard = TEST_LOCK.lock().unwrap();
        set_config(Config::from_strings("190.98.192.0/18", "10000-20000"));
        ACTIVE_FLAG.store(true, Ordering::Release);

        let ip = "177.12.34.56";
        let mut io = make_io(ip, 51234);
        unsafe { try_rewrite(&mut io) };

        let rewritten = unsafe {
            std::str::from_utf8(slice::from_raw_parts(io.ptr as *const u8, io.len)).unwrap()
        };
        let parsed: Ipv4Addr = rewritten.parse().unwrap();
        assert_eq!(parsed.octets()[0], 190);
        assert_eq!(parsed.octets()[1], 98);
        assert!((10000..=20000).contains(&(io.port as u16)));

        clear_state();
    }

    #[test]
    fn try_rewrite_skips_when_inactive() {
        let _guard = TEST_LOCK.lock().unwrap();
        set_config(Config::from_strings("190.98.192.0/18", "10000-20000"));
        ACTIVE_FLAG.store(false, Ordering::Release);

        let ip = "177.12.34.56";
        let mut io = make_io(ip, 51234);
        let orig_ptr = io.ptr;
        unsafe { try_rewrite(&mut io) };

        assert_eq!(io.ptr, orig_ptr);
        assert_eq!(io.len, ip.len());
        assert_eq!(io.port, 51234);
    }

    #[test]
    fn try_rewrite_skips_non_ipv4_and_zero_port() {
        let _guard = TEST_LOCK.lock().unwrap();
        set_config(Config::from_strings("190.98.192.0/18", "10000-20000"));
        ACTIVE_FLAG.store(true, Ordering::Release);

        let non_ip = "not.an.ip.v4";
        let mut io1 = make_io(non_ip, 51234);
        let orig_ptr1 = io1.ptr;
        unsafe { try_rewrite(&mut io1) };
        assert_eq!(io1.ptr, orig_ptr1);
        assert_eq!(io1.port, 51234);

        let ip = "177.12.34.56";
        let mut io2 = make_io(ip, 0);
        let orig_ptr2 = io2.ptr;
        unsafe { try_rewrite(&mut io2) };
        assert_eq!(io2.ptr, orig_ptr2);
        assert_eq!(io2.port, 0);

        clear_state();
    }

    #[test]
    fn try_rewrite_skips_when_config_invalid() {
        let _guard = TEST_LOCK.lock().unwrap();
        set_config(Config::from_strings("not-a-cidr", "10000-20000"));
        ACTIVE_FLAG.store(true, Ordering::Release);

        let ip = "177.12.34.56";
        let mut io = make_io(ip, 51234);
        let orig_ptr = io.ptr;
        unsafe { try_rewrite(&mut io) };

        assert_eq!(io.ptr, orig_ptr);
        assert_eq!(io.port, 51234);

        clear_state();
    }

    #[test]
    fn try_rewrite_skips_until_configured() {
        let _guard = TEST_LOCK.lock().unwrap();
        clear_config();
        ACTIVE_FLAG.store(true, Ordering::Release);

        let mut io = make_io("177.12.34.56", 51234);
        let orig_ptr = io.ptr;
        unsafe { try_rewrite(&mut io) };

        assert_eq!(io.ptr, orig_ptr);
        assert_eq!(io.port, 51234);

        clear_state();
    }

    #[test]
    fn clear_state_preserves_original_pointer() {
        let _guard = TEST_LOCK.lock().unwrap();
        let sentinel = 0x1234_5678_usize as *mut c_void;
        ORIGINAL.store(sentinel, Ordering::Release);
        ACTIVE_FLAG.store(true, Ordering::Release);

        clear_state();

        assert!(!ACTIVE_FLAG.load(Ordering::Acquire));
        assert_eq!(ORIGINAL.load(Ordering::Acquire), sentinel);
    }

    #[test]
    fn status_json_reports_config_validity() {
        let _guard = TEST_LOCK.lock().unwrap();
        set_config(Config::from_strings("190.98.192.0/18", "10000-20000"));
        let valid: serde_json::Value = serde_json::from_str(&status_json()).unwrap();
        assert_eq!(valid["configValid"], serde_json::Value::Bool(true));

        set_config(Config::from_strings("bad", "10000-20000"));
        let invalid: serde_json::Value = serde_json::from_str(&status_json()).unwrap();
        assert_eq!(invalid["configValid"], serde_json::Value::Bool(false));
    }
}
