# AGENTS.md

Guidance for AI coding agents working in **VideoGuardBypasser**.

## Project Overview

VideoGuardBypasser restores Discord **Go Live** and **video chat** features in Brazil across two client mods:

- **Vencord** (Discord Desktop / Electron): [vencord/index.ts](vencord/index.ts)
- **Sunbird** (Discord Phoenix native Rust/GPUI client): [sunbird/video-guard-bypasser.ts](sunbird/video-guard-bypasser.ts) + Rust `cdylib` in [sunbird/native/](sunbird/native/)

The bypass targets two independent enforcement layers:

1. **Client-side UI gate (`2026-08-video-guard`)**: Experiment flag that disables camera/screenshare controls and hides streams.
2. **Server-side media gate (`SELECT_PROTOCOL`, Voice Op `1`)**: Media servers (`*.discord.media`) infer geolocation from the client-reported UDP IPv4 address and port (CWE-20). Both plugins rewrite `protocol === "udp"` payloads with a random IPv4 from configured CIDR subnets and a random port in `1024–65535`.

## Repository Map

```text
vencord/
  index.ts                 # Vencord userplugin (standalone file copied into Vencord builds)
  vencord.d.ts             # Minimal ambient types for standalone editor/tsc checking
  tsconfig.json
  docs/README.{en,pt-BR}.md
sunbird/
  video-guard-bypasser.ts  # Sunbird plugin (stripped to .js via Node's stripTypeScriptTypes)
  phoenix.d.ts             # Sunbird `phoenix` API type definitions
  tsconfig.json
  docs/README.{en,pt-BR}.md
  native/                  # Rust cdylib (edition 2024) + offline `check-binary` CLI
    src/lib.rs             # C ABI entry points: sunbird_native_init/unload, vgb_{configure,status,unhook}
    src/sunbird_api.rs     # Exact C ABI mirror of Sunbird's `SunbirdApi` (ABI_VERSION = 1)
    src/locate.rs          # phoenix-sigs locator intersecting 7 SelectProtocol JSON keys
    src/hook.rs            # ShadowHook inline detour + naked tail-jump trampolines (arm64/x86_64)
    src/config.rs          # CIDR/port parsing + lock-free xorshift64* PRNG
    src/bin/check_binary.rs# Offline verifier for PE64/ELF/Mach-O Discord Phoenix binaries
installer/
  sh/{00..90}-*.sh         # Modular Bash installer sources (bundled into dist/install.sh)
  ps1/{00..90}-*.ps1       # Modular PowerShell installer sources (bundled into dist/install.ps1)
install.sh, install.ps1    # DEPRECATED stubs for legacy raw.githubusercontent.com URLs (do not put installer logic here)
scripts/
  build-release.ts         # Zero-dep Node 24+ release packager (bundles installers, strips Sunbird TS, emits external.json + SHA256SUMS.txt)
  dev-sunbird.ts           # Local Sunbird build + native cache installer (auto-detects sibling ../sunbird)
  sync-types.ts            # Syncs sunbird/phoenix.d.ts from the Sunbird rev pinned in sunbird/native/Cargo.toml
  test-installer.ts        # Automated 11-scenario PTY/error-screen test harness for install.sh
package.json               # Dev-only tooling (typescript, @types/node) + pnpm scripts; zero runtime dependencies
docs/
  README.{en,pt-BR}.md     # Main bilingual docs (root README.md symlinks to docs/README.pt-BR.md)
.github/workflows/
  verify-vencord.yml       # Clones Vendicated/Vencord, drops in vencord/index.ts, runs pnpm test:ts & pnpm build
  verify-sunbird.yml       # tsc, build-release, bash -n, shellcheck, pwsh parse, node --check, cargo test/check
  release.yml              # 6-target native Rust build matrix + build-release --require-native + gh release create
```

## Non-Negotiable Invariants

### 1. No Silent Fallback on Invalid Configuration
- Both Vencord and Sunbird plugins must **disable rewriting** (pass original data through untouched) when `subnets` has no valid IPv4 CIDR or `portRange` is outside `1024–65535`.
- Never silently fall back to defaults. Always surface a deduplicated localized error notice/toast (`en` and `pt-BR`).
- In Sunbird, `syncNativeConfig()` must still call `vgb_configure` with invalid values so the native library clears its active config rather than keeping stale valid state.

### 2. Vencord Plugin Constraints
- Patch `2026-08-video-guard` **in memory** via webpack `patches`. Never write persistent overrides to `ApexExperimentStore` or local storage.
- `vencord/index.ts` must remain self-contained (no relative imports outside Vencord's `@api/*`, `@utils/*`, `@webpack/*` aliases), because CI and the installer copy only `vencord/index.ts` into `Vencord/src/userplugins/videoGuardBypasser/index.ts`.

### 3. Sunbird TypeScript Stripping Constraints
- `sunbird/video-guard-bypasser.ts` is compiled with Node 24+ `stripTypeScriptTypes(src, { mode: "strip" })` with **zero npm dependencies**.
- **Do not** use TypeScript features that require runtime emit/transforms (`enum`, `namespace`, parameter properties, decorators). Stick to type-only syntax (`interface`, `type`, type annotations, `as` casts).
- Preserve the top `// @description`, `// @version`, `// @author`, `// @platform`, `// @permissions` comment headers and the `const NATIVE_BUILDS = { ... };` block—`scripts/build-release.ts` parses and rewrites them directly.

### 4. Sunbird Native Library ABI & Concurrency Safety
- `SunbirdApi` in `sunbird/native/src/sunbird_api.rs` must match `sunbird/crates/runtime/src/native.rs` (`ABI_VERSION = 1`) field-for-field.
- **Original trampoline pointer (`ORIGINAL`)**:
  - Pass `ORIGINAL.as_ptr()` (`AtomicPtr<c_void>`) directly into `SunbirdApi::hook` so ShadowHook populates it *before* patching `target`. Never copy from a stack local after `hook` returns.
  - **Never zero `ORIGINAL`** in `clear_state()` / `sunbird_native_unload()`: Sunbird runs `sunbird_native_unload()` *before* detaching hooks, so a concurrent call during teardown must still tail-jump to the valid original trampoline. Gate rewriting with `ACTIVE_FLAG` instead.
- **Reloads**: Sunbird keeps loaded `cdylib` images mapped for the lifetime of the process and assigns a new `context` ID on reload. Keep `API` in `RwLock<Option<SunbirdApi>>` (never `OnceLock`).
- **Mid-session artifact switching**: Sunbird only retires a previous live library if it has the same `sha256`. Call `vgb_unhook` on the old `nativeLibId` before calling `phoenix.native.load` for a different artifact.
- **Trampolines**: `detour_trampoline` hooks an `extern "Rust"` function (`SelectProtocol` builder in `libdiscord/crates/voice/src/protocol.rs`). Keep all 3 ABI implementations (`aarch64`, SysV `x86_64`, Win64 `x86_64`) aligned, preserve `sret` and caller stack frame, wrap `try_rewrite` in `panic::catch_unwind`, and validate UTF-8 / IPv4 / non-zero port before touching registers.

### 5. Installers & Packaging
- Edit modular files under `installer/sh/` and `installer/ps1/`, **not** root `install.sh`/`install.ps1` (which are deprecation stubs) or `dist/` (which is gitignored build output).
- Keep `installer/sh/` and `installer/ps1/` feature-equivalent and bilingual (`en` and `pt`).
- `dist/install.ps1` must remain **UTF-8 without BOM** so `irm ... | iex` does not fail on a leading `U+FEFF`.
- SHA-256 verification must **fail closed** if no hash tool is available or if a checksum mismatches.

### 6. Formatting, Licensing & Localization
- Follow [.editorconfig](.editorconfig): 4 spaces for code, 2 spaces for YAML/JSON/Markdown, LF line endings, UTF-8.
- Preserve GPL-3.0-or-later headers on source files.
- Keep `en` and `pt-BR` strings and docs (`docs/`, `vencord/docs/`, `sunbird/docs/`) in sync when changing user-facing behavior or settings.

## Verification Commands

Run the relevant checks after making changes:

```sh
# 1. Rust native library tests + offline binary checker
cargo test --manifest-path sunbird/native/Cargo.toml
cargo check --manifest-path sunbird/native/Cargo.toml --features offline --bins

# 2. Offline locator check against a Discord Phoenix binary (optional)
cargo run --release --features offline --manifest-path sunbird/native/Cargo.toml --bin check-binary -- <path-to-discord-binary>

# 3. Release packager + syntax/checksum checks (Node 24+)
node scripts/build-release.ts --tag v0.0.0-ci --out /tmp/vgb-ci
bash -n /tmp/vgb-ci/install.sh
shellcheck -s bash -S warning /tmp/vgb-ci/install.sh
node --check /tmp/vgb-ci/video-guard-bypasser.js
(cd /tmp/vgb-ci && shasum -a 256 -c SHA256SUMS.txt)

# 4. TypeScript type-checking (after `pnpm install`)
pnpm typecheck

# 5. Verify sunbird/phoenix.d.ts matches pinned Sunbird rev
pnpm sync:types --check

# 6. Automated Bash installer error-handling tests
pnpm test:installer -- --lang en

# 7. Local Sunbird build + native cache setup
pnpm dev:sunbird -- --install
```

## Commit Style

Use Conventional Commits matching the repository history:
- `fix(sunbird): ...`
- `feat(vencord): ...`
- `fix(installer): ...`
- `refactor(release): ...`
- `docs: ...` / `chore(github): ...`
