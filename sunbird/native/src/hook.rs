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
use std::net::Ipv4Addr;
use std::panic::{self, AssertUnwindSafe};
use std::slice;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Mutex, OnceLock, RwLock};

use crate::config::Config;
use crate::locate::SelectProtocolUdp;
use crate::sunbird_api::SunbirdApi;

static API: OnceLock<SunbirdApi> = OnceLock::new();
static ORIGINAL: AtomicUsize = AtomicUsize::new(0);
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
    let _ = API.set(api);
}

pub fn set_config(cfg: Config) {
    if let Ok(mut guard) = CONFIG.write() {
        *guard = Some(cfg);
    }
}

pub fn set_error(msg: impl Into<String>) {
    if let Ok(mut guard) = LAST_ERROR.lock() {
        *guard = Some(msg.into());
    }
}

pub fn clear_state() {
    ACTIVE_FLAG.store(false, Ordering::Release);
    ORIGINAL.store(0, Ordering::Release);
    if let Ok(mut guard) = LAYOUT.write() {
        *guard = None;
    }
}

pub fn status_json() -> String {
    let hooked = ACTIVE_FLAG.load(Ordering::Acquire);
    let rewrites = REWRITE_COUNT.load(Ordering::Relaxed);
    let error = LAST_ERROR.lock().ok().and_then(|g| g.clone());
    let layout = LAYOUT.read().ok().and_then(|g| *g);

    serde_json::json!({
        "hooked": hooked,
        "rewrites": rewrites,
        "layout": layout,
        "error": error,
    })
    .to_string()
}

/// Installs the inline detour on `layout.builder` via Sunbird's ShadowHook.
pub fn install(api: &SunbirdApi, layout: SelectProtocolUdp) -> Result<(), String> {
    let detour_addr = detour_trampoline as *const () as usize;
    let orig = unsafe { api.install_hook(layout.builder, detour_addr) }
        .map_err(|rc| format!("SunbirdApi::hook failed with code {rc}"))?;

    ORIGINAL.store(orig, Ordering::Release);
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
    let orig = ORIGINAL.load(Ordering::Acquire);
    if io.is_null() {
        return orig;
    }

    let _ = panic::catch_unwind(AssertUnwindSafe(|| unsafe {
        try_rewrite(&mut *io);
    }));

    orig
}

unsafe fn try_rewrite(io: &mut RewriteIo) {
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
    if let Some(api) = API.get() {
        api.info(&format!(
            "SelectProtocol UDP rewritten: {orig_str}:{orig_port} -> {spoof_ip}:{spoof_port}"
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
