<h1 align="center">VideoGuardBypasser — Vencord</h1>

<p align="center">
    <a href="/docs/README.en.md">← Back to main README</a>
</p>

<p align="center"><strong>English</strong> · <a href="/vencord/docs/README.pt-BR.md">Português (Brasil)</a></p>

Technical implementation details and manual installation guide for the [Vencord](https://vencord.dev/) version of VideoGuardBypasser ([vencord/index.ts](/vencord/index.ts)).

For automated installation via script (recommended), see the [main README](/docs/README.en.md#vencord-automated-script).

## Technical implementation

The plugin uses two in-memory Vencord webpack `patches`:

### 1. Client-side (`2026-08-video-guard`)

Instead of writing persistent overrides into `ApexExperimentStore`, the plugin patches the webpack module defining `name:"2026-08-video-guard"` directly in memory, rewriting `videoEnabled:!1` to `videoEnabled:!0` across all variations ([vencord/index.ts](/vencord/index.ts#L204-L210)):

- Nothing is persisted to Discord's local storage.
- Disabling or uninstalling the plugin (and restarting Discord) cleanly restores original behavior.
- Eliminates startup race conditions before user login.

### 2. Server-side (`selectProtocol`)

The second patch hooks `selectProtocol` inside Discord's voice WebSocket module ([vencord/index.ts](/vencord/index.ts#L211-L219)) and delegates to `onSelectProtocol` ([vencord/index.ts](/vencord/index.ts#L238-L263)):

- When `protocol === "udp"`, picks a uniformly random IPv4 address across all configured CIDR **Subnets** (excluding network and broadcast addresses for prefixes `≤ /30`) and a random port within **Port range**.
- If **Subnets** or **Port range** is invalid, displays an error notification (deduplicated per distinct bad value) and returns `data` unmodified with no silent fallback.

> [!NOTE]
> **Vesktop & Browser**: Web/Vesktop clients negotiate WebRTC over ICE/SDP rather than sending `protocol: "udp"` with a client-reported IP/port in `selectProtocol`. See [issue #1](https://github.com/caiostoduto/VideoGuardBypasser/issues/1) for compatibility notes.

## Manual installation

This is a [Vencord](https://vencord.dev) _userplugin_ and must be built as part of a checkout of its source code. Read the [Building Vencord](https://docs.vencord.dev/installing/#building-vencord) guide before proceeding.

```sh
# Building Vencord (https://docs.vencord.dev/installing/#building-vencord)
git clone https://github.com/Vendicated/Vencord
cd Vencord
pnpm install --frozen-lockfile

# Custom Plugins (https://docs.vencord.dev/installing/custom-plugins/)
mkdir -p src/userplugins/videoGuardBypasser
curl -fsSL https://github.com/caiostoduto/VideoGuardBypasser/releases/latest/download/vencord-index.ts -o src/userplugins/videoGuardBypasser/index.ts

pnpm build # or pnpm buildWeb
pnpm inject # Discord Desktop only
```

After installation, restart Discord. On Discord Desktop, you may need to run `pnpm inject` again after a Discord update<sup>[∗](https://www.reddit.com/r/VencordHelp/comments/1w44ddj/issues_after_every_discord_update/)</sup>.

## Installer development

The installers (`install.sh` and `install.ps1`) are maintained as modular scripts under [installer/sh/](/installer/sh) and [installer/ps1/](/installer/ps1) and bundled into single-file release assets by [scripts/build-release.ts](/scripts/build-release.ts).

To build a local test bundle (Node 24+):

```sh
node scripts/build-release.ts --tag v0.0.0-dev --out dist
```

## Settings

| Setting | Default value | Description |
| --- | --- | --- |
| **Subnets** | `190.98.192.0/18` | IPv4 ranges in CIDR notation, separated by spaces. |
| **Port range** | `10000-20000` | Inclusive range in `min-max` format; both ports must be between `1024` and `65535`. |
