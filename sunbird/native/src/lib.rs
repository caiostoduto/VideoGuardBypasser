//! Sunbird native library entry points for VideoGuardBypasser.

mod config;
mod hook;
pub mod locate;
mod sunbird_api;

use std::ffi::c_void;
use std::slice;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, MutexGuard, PoisonError};
use std::thread;

use phoenix_hook::image::Image;
use phoenix_sigs::index::{Index, Isa, Parts};

use crate::config::{Config, RawConfig};
use crate::locate::SelectProtocolUdp;
use crate::sunbird_api::{ABI_VERSION, Reply, SunbirdApi};

const CACHE_KEY: &str = "select_protocol_udp_v2";

/// Monotonic generation bumped on every init and unload so a slow background
/// locator thread can never install a stale hook after the plugin unloads or reloads.
static GENERATION: AtomicU64 = AtomicU64::new(0);

/// Held while installing or removing the hook, so that checking `GENERATION` and
/// installing is one step as far as unload and `vgb_unhook` are concerned.
static LIFECYCLE: Mutex<()> = Mutex::new(());

fn lock_lifecycle() -> MutexGuard<'static, ()> {
    LIFECYCLE.lock().unwrap_or_else(PoisonError::into_inner)
}

fn next_generation() -> u64 {
    GENERATION.fetch_add(1, Ordering::AcqRel) + 1
}

fn is_current_generation(expected: u64) -> bool {
    GENERATION.load(Ordering::Acquire) == expected
}

/// Called by Sunbird after `phoenix.native.load(url, sha256)` verifies the library.
///
/// # Safety
/// `api` must point to a valid `SunbirdApi` struct provided by Sunbird.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sunbird_native_init(api: *const SunbirdApi) -> i32 {
    if api.is_null() {
        return -1;
    }
    let api = unsafe { *api };
    if api.version != ABI_VERSION {
        return -2;
    }

    let _lifecycle = lock_lifecycle();
    let generation = next_generation();
    hook::set_api(api);
    // The hook may go live below, before the JS plugin calls `vgb_configure`.
    // Rewrite nothing until then rather than assuming the default settings.
    hook::clear_config();

    // Fast path: if we already located SelectProtocol on this Discord build,
    // Sunbird returns the cached JSON with addresses rebased to this run's ASLR slide.
    if let Some(cached_json) = api.get_cached(CACHE_KEY)
        && let Ok(layout) = serde_json::from_str::<SelectProtocolUdp>(&cached_json)
    {
        match hook::install(&api, layout) {
            Ok(()) => {
                api.info(&format!(
                    "SelectProtocol UDP hook installed from cache @ {:#x}",
                    layout.builder
                ));
                return 0;
            }
            Err(err) => {
                api.warn(&format!("cached SelectProtocol hook failed ({err}), re-scanning"));
            }
        }
    }

    // Slow path: `api.index()` may take a few seconds on first run, so Sunbird
    // recommends running it on a background thread.
    thread::Builder::new()
        .name("vgb-locate".to_owned())
        .spawn(move || locate_and_install(api, generation))
        .ok();

    0
}

/// Called by Sunbird when the plugin unloads or reloads, right before Sunbird
/// removes all hooks installed by this library.
#[unsafe(no_mangle)]
pub extern "C" fn sunbird_native_unload() {
    let _lifecycle = lock_lifecycle();
    next_generation();
    hook::clear_state();
}

/// Updates the active CIDR subnets and port range from the JS plugin.
/// Expects JSON: `{ "subnets": "...", "portRange": "..." }`.
///
/// # Safety
/// `arg` must be valid for `len` bytes if non-null; `reply` must be valid if called.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vgb_configure(
    arg: *const u8,
    len: usize,
    reply: Reply,
    slot: *mut c_void,
) {
    if arg.is_null() || len == 0 {
        send_reply(reply, slot, br#"{"ok":false,"error":"empty argument"}"#);
        return;
    }
    let bytes = unsafe { slice::from_raw_parts(arg, len) };
    let Ok(raw) = serde_json::from_slice::<RawConfig>(bytes) else {
        send_reply(reply, slot, br#"{"ok":false,"error":"invalid JSON"}"#);
        return;
    };

    let cfg = Config::from_strings(&raw.subnets, &raw.port_range);
    let total = cfg.total_addresses;
    let ports = cfg.ports;
    hook::set_config(cfg);

    let msg = serde_json::json!({
        "ok": total > 0 && ports.is_some(),
        "totalAddresses": total,
        "minPort": ports.map(|p| p.min),
        "maxPort": ports.map(|p| p.max),
    })
    .to_string();
    send_reply(reply, slot, msg.as_bytes());
}

/// Returns JSON status of the native hook (`hooked`, `rewrites`, `configValid`, `layout`, `error`).
///
/// # Safety
/// `reply` must be valid when called with `slot`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vgb_status(
    _arg: *const u8,
    _len: usize,
    reply: Reply,
    slot: *mut c_void,
) {
    let json = hook::status_json();
    send_reply(reply, slot, json.as_bytes());
}

/// Removes the active inline hook and cancels any pending background locator.
/// Used by the JS plugin before loading a different native library mid-session.
///
/// # Safety
/// `reply` must be valid when called with `slot`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vgb_unhook(
    _arg: *const u8,
    _len: usize,
    reply: Reply,
    slot: *mut c_void,
) {
    let result = {
        let _lifecycle = lock_lifecycle();
        next_generation();
        hook::unhook_active()
    };
    let msg = match result {
        Ok(unhooked) => serde_json::json!({ "ok": true, "unhooked": unhooked }).to_string(),
        Err(err) => serde_json::json!({ "ok": false, "error": err }).to_string(),
    };
    send_reply(reply, slot, msg.as_bytes());
}

fn send_reply(reply: Reply, slot: *mut c_void, bytes: &[u8]) {
    unsafe {
        reply(slot, bytes.as_ptr(), bytes.len());
    }
}

fn locate_and_install(api: SunbirdApi, generation: u64) {
    let parts_ptr = unsafe { (api.index)(api.context) }.cast::<Parts>();
    if !is_current_generation(generation) {
        return;
    }
    if parts_ptr.is_null() {
        let msg = "Sunbird binary index is unavailable on this platform";
        api.error(msg);
        hook::set_error(msg);
        return;
    }
    let parts: &'static Parts = unsafe { &*parts_ptr };

    let Some(image) = find_host_image(parts.base) else {
        let msg = format!("host image at base {:#x} not found", parts.base);
        api.error(&msg);
        hook::set_error(msg);
        return;
    };

    let index = match unsafe { Index::from_parts(&image, Isa::HOST, parts) } {
        Ok(ix) => ix,
        Err(err) => {
            let msg = format!("Index::from_parts failed: {err}");
            api.error(&msg);
            hook::set_error(msg);
            return;
        }
    };

    let layout = match locate::select_protocol_udp(&index) {
        Ok(found) => found,
        Err(err) => {
            let msg = format!("failed to locate SelectProtocol UDP builder: {err}");
            api.error(&msg);
            hook::set_error(msg);
            return;
        }
    };

    let _lifecycle = lock_lifecycle();
    if !is_current_generation(generation) {
        return;
    }

    if let Err(err) = hook::install(&api, layout) {
        api.error(&err);
        hook::set_error(err);
        return;
    }

    if let Ok(json) = serde_json::to_string(&layout) {
        api.set_cached(CACHE_KEY, &json);
    }

    api.info(&format!(
        "SelectProtocol UDP hook installed @ {:#x}",
        layout.builder
    ));
}

fn find_host_image(base: usize) -> Option<Image<'static>> {
    unsafe { Image::loaded() }.into_iter().find(|img| {
        img.segments
            .iter()
            .map(|seg| seg.addr)
            .min()
            .unwrap_or(0)
            == base
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generation_invalidates_previous_runs() {
        let first = next_generation();
        assert!(is_current_generation(first));

        let second = next_generation();
        assert_ne!(first, second);
        assert!(!is_current_generation(first));
        assert!(is_current_generation(second));
    }
}
