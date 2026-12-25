<h1 align="center">VideoGuardBypasser — Sunbird (Discord Phoenix)</h1>

<p align="center">
    <a href="/docs/README.en.md">← Back to main README</a>
</p>

<p align="center"><strong>English</strong> · <a href="/sunbird/docs/README.pt-BR.md">Português (Brasil)</a></p>

Technical implementation details and local installation guide for the [Sunbird](https://sunbird.tools/) port of VideoGuardBypasser for **Discord Phoenix** (Desktop).

For quick installation via Sunbird's plugin repository (with automatic updates), see the [main README](/docs/README.en.md#sunbird-discord-phoenix).

> [!IMPORTANT]
> This version requires a **Sunbird** build with [sunbird-tools/sunbird#1044](https://github.com/sunbird-tools/sunbird/pull/1044) (`phoenix.voice.onSend`, permission: `gateway-send`). On older Sunbird builds without it, the plugin shows an error notice and disables `SelectProtocol` rewriting.

## Technical implementation

The entire Sunbird port lives in a single pure TypeScript/JavaScript plugin file — **[video-guard-bypasser.ts](/sunbird/video-guard-bypasser.ts)** (stripped to `.js` with zero runtime dependencies via Node 24+'s `stripTypeScriptTypes` during build/release, typed against [phoenix.d.ts](/sunbird/phoenix.d.ts)). No native Rust library or binary patching is required.

It requests the permissions `gateway`, `gateway-send`, and `discord`, and handles both bypass layers:

1. **Client-side experiment gate (`2026-08-video-guard`)**:
   - Hooks `phoenix.gateway.ready`, `phoenix.gateway.stateUpdate`, and experiment HTTP responses (`phoenix.discord.onResponse` matching `experiments`).
   - Strips `2026-08-video-guard` from Apex experiment payloads (`apex_experiments` / `assignments`) and sets legacy `experiments` entries to variant `-1`. *(If enabled mid-session after Phoenix has already cached experiments, restart Discord Phoenix once so the gate is intercepted at startup.)*
2. **Server-side media gate (`SELECT_PROTOCOL`, Voice Op `1`)**:
   - Intercepts outgoing Voice Gateway op `1` frames via `phoenix.voice.onSend(1, ...)`.
   - For `protocol === "udp"` payloads, validates `subnets` and `portRange`, replaces `data.address` and `data.port` with a random IPv4 address from your configured CIDR ranges and a random port in `min–max`, and returns the updated payload without mutating extra fields or logging the original IP.
   - If either setting is invalid, displays a deduplicated localized toast (`en` or `pt-BR`) and passes payloads through untouched (no silent fallback).

## Platform support

Requires a Sunbird Desktop build with [sunbird-tools/sunbird#1044](https://github.com/sunbird-tools/sunbird/pull/1044).

| Platform | Architecture | Notes |
| --- | --- | --- |
| macOS | `arm64` / `x86_64` | Pure JS plugin (no native artifact needed) |
| Linux | `x86_64` / `arm64` | Pure JS plugin (no native artifact needed) |
| Windows | `x86_64` / `arm64` | Pure JS plugin (no native artifact needed) |

## Local development

### Build & install locally (Node 24+)

Strips `sunbird/video-guard-bypasser.ts` into `dist/video-guard-bypasser.js` and optionally copies it straight into Sunbird's local `plugins/` folder:

```sh
node scripts/dev-sunbird.ts            # writes dist/video-guard-bypasser.js
node scripts/dev-sunbird.ts --install  # also copies into Sunbird's plugins/ folder
```

You can also pass `--plugins-dir <path>` to target a custom plugins directory.

### Syncing `phoenix.d.ts`

```sh
pnpm sync:types             # fetches crates/runtime/phoenix.d.ts from Sunbird main
pnpm sync:types -- --local  # syncs from sibling ../sunbird checkout
```

### Manual installation

1. Run `node scripts/dev-sunbird.ts` to produce `dist/video-guard-bypasser.js`.
2. In Discord Phoenix, open **Settings → Sunbird → Plugins → + File** and select `dist/video-guard-bypasser.js`.
3. Click **Check hook status** (or open DevTools with `Cmd+Shift+X` / `Ctrl+Shift+X`) to confirm `SelectProtocol hook active`.

## Settings

| Setting | Default value | Description |
| --- | --- | --- |
| **Subnets** | `190.98.192.0/18` | IPv4 ranges in CIDR notation, separated by spaces. |
| **Port range** | `10000-20000` | Inclusive range in `min-max` format; both ports must be between `1024` and `65535`. |
| **Check hook status** | *(button)* | Shows whether the `SelectProtocol` voice gateway hook is active and how many endpoints it has rewritten. |
