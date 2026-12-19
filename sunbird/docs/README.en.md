<h1 align="center">VideoGuardBypasser — Sunbird (Discord Phoenix)</h1>

<p align="center">
    <a href="/docs/README.en.md">← Back to main README</a>
</p>

<p align="center"><strong>English</strong> · <a href="/sunbird/docs/README.pt-BR.md">Português (Brasil)</a></p>

Technical implementation details, building from source, and local installation guide for the [Sunbird](https://sunbird.tools/) port of VideoGuardBypasser for **Discord Phoenix** (Desktop).

For quick installation via Sunbird's plugin repository (with automatic updates), see the [main README](/docs/README.en.md#sunbird-discord-phoenix).

## Technical implementation

Sunbird's JS/WASM plugin API (`phoenix.gateway.onSend`) only intercepts the main Discord gateway (`libdiscord_gateway`), not the separate voice media WebSocket (`*.discord.media`) where `SelectProtocol` (Voice Op `1`) is sent.

To work on stock Sunbird without patching Sunbird itself, this port splits into two pieces:

1. **[video-guard-bypasser.ts](/sunbird/video-guard-bypasser.ts)** — TypeScript plugin (stripped to `.js` with zero dependencies via Node 24+'s `stripTypeScriptTypes` during build/release, typed against [phoenix.d.ts](/sunbird/phoenix.d.ts)) that:
   - Exposes plugin settings (`Subnets`, `Port range`, CPU architecture, custom native library URL/SHA-256, and a hook status button) with `en` and `pt-BR` translations.
   - Disables the `2026-08-video-guard` experiment in `READY` (`phoenix.gateway.ready`) and experiment HTTP responses (`phoenix.discord.onResponse` on `*experiments*`), covering both Apex (`apex_experiments` / `assignments`) and legacy (`experiments`) formats. *(If enabled mid-session after Phoenix has already cached experiments, restart Discord Phoenix once so the gate is intercepted at startup.)*
   - Loads the native library via `phoenix.native.load(url, sha256)` and pushes subnet/port config changes through `vgb_configure`. Invalid values show an error toast and disable rewriting in the native library (no silent fallback).
2. **[native/](/sunbird/native)** — A Rust `cdylib` (`video-guard-bypasser-native`) that:
   - Uses `SunbirdApi.index` and `phoenix-sigs` to locate the UDP `SelectProtocol` JSON builder in `libdiscord/crates/voice/src/protocol.rs` by intersecting loaders of `"protocol"`, `"data"`, `"address"`, `"port"`, `"mode"`, `"codecs"`, and `"rtc_connection_id"` (no hardcoded offsets).
   - Caches the located address per Discord build via `SunbirdApi.cache` so subsequent launches hook immediately without re-indexing.
   - Hooks the builder via `SunbirdApi.hook` (ShadowHook) using a naked tail-jump trampoline that inspects `(address.ptr, address.len, port)`, verifies `address` parses as an IPv4 address, swaps them to a random endpoint from your configured subnets and port range in a thread-local buffer, and tail-jumps to the original function with `sret` and all trailing register/stack arguments untouched.

## Platform support

| Platform | Architecture | Status |
| --- | --- | --- |
| macOS | `arm64` (Apple Silicon) | Verified live on Discord Phoenix (`2.0.101321`) |
| macOS | `x86_64` | Locator & ABI verified offline (`2.0.101321`) |
| Linux | `x86_64` | Locator & ABI verified offline (`2.0.101321`) |
| Linux | `arm64` | Locator & ABI verified offline (`0.1.0.2498`) |
| Windows | `x86_64` | Locator & ABI verified offline (`2.0.101321`) |
| Windows | `arm64` | Locator & ABI verified offline (`2.0.101321`) |

## Local development & offline verification

### One-command local dev script (Node 24+ & Rust)

Builds `sunbird/native` in release mode, copies `<sha256>.<ext>` into Sunbird's local `native/` cache (no HTTPS hosting required), and emits `dist/video-guard-bypasser.js` with your local hash pre-baked:

```sh
node scripts/dev-sunbird.ts            # writes dist/video-guard-bypasser.js
node scripts/dev-sunbird.ts --install  # also copies straight into Sunbird's plugins/ folder
```

### Offline locator check against any Discord Phoenix binary

You can test `locate::select_protocol_udp` against PE64 (Windows), ELF (Linux), or Mach-O (macOS) binaries from any host OS:

```sh
cargo run --release --features offline --manifest-path sunbird/native/Cargo.toml --bin check-binary -- <path-to-discord-binary>
```

## Building from source

Prerequisites: Rust toolchain (edition 2024).

```sh
cd sunbird/native
cargo build --release
```

The compiled library will be at:
- **macOS**: `target/release/libvideo_guard_bypasser_native.dylib`
- **Linux**: `target/release/libvideo_guard_bypasser_native.so`
- **Windows**: `target/release/video_guard_bypasser_native.dll`

Compute its SHA-256 checksum:

```sh
shasum -a 256 target/release/libvideo_guard_bypasser_native.dylib
```

## Manual / local installation (no HTTPS hosting required)

`phoenix.native.load(url, sha256)` requires an `https://` URL and a 64-character hex SHA-256 checksum, **but** Sunbird checks its local `native/` cache before making any network request. If `<sunbird_home>/native/<sha256>.<ext>` already exists and matches `sha256`, no download occurs:

- **macOS**: `~/Library/Application Support/libdiscord/sunbird/native/<sha256>.dylib`
- **Linux**: `~/.local/share/discord-phoenix/sunbird/native/<sha256>.so`
- **Windows**: `%LOCALAPPDATA%\DiscordPhoenix\sunbird\native\<sha256>.dll`

Example on macOS:

```sh
LIB=sunbird/native/target/release/libvideo_guard_bypasser_native.dylib
SHA=$(shasum -a 256 "$LIB" | awk '{print $1}')
mkdir -p "$HOME/Library/Application Support/libdiscord/sunbird/native"
cp "$LIB" "$HOME/Library/Application Support/libdiscord/sunbird/native/${SHA}.dylib"
echo "SHA-256: $SHA"
```

Then:
1. In Discord Phoenix, open **Settings → Sunbird → Plugins → + File** and select `dist/video-guard-bypasser.js` (generated by `node scripts/dev-sunbird.ts`).
2. Accept Sunbird's native-code permission prompt when asked.
3. Open the plugin's settings page and set:
   - **Custom native library URL**: any placeholder `https://` URL (e.g. `https://local.invalid/vgb.dylib`)
   - **Custom native library SHA-256**: the `$SHA` printed above
4. The library loads automatically once both fields are valid. Click **Check native hook status** (or open DevTools with `Cmd+Shift+X` / `Ctrl+Shift+X`) to confirm `SelectProtocol hooked`.

## Settings

| Setting | Default value | Description |
| --- | --- | --- |
| **Subnets** | `190.98.192.0/18` | IPv4 ranges in CIDR notation, separated by spaces. |
| **Port range** | `10000-20000` | Inclusive range in `min-max` format; both ports must be between `1024` and `65535`. |
| **CPU architecture** | `arm64` (macOS) / `x86_64` (Windows & Linux) | Selects which entry in `NATIVE_BUILDS` to load when custom URL/SHA-256 are empty. |
| **Custom native library URL** | *(empty)* | Optional `https://` URL overriding `NATIVE_BUILDS`. |
| **Custom native library SHA-256** | *(empty)* | Optional 64-char hex SHA-256 matching the custom URL. |
| **Check native hook status** | *(button)* | Shows whether the `SelectProtocol` UDP hook is active and how many endpoints it has rewritten. |
