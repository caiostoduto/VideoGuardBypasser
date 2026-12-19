<h1 align="center">VideoGuardBypasser</h1>

<p align="center">
    <a href="https://discord.com"><img src="https://img.shields.io/badge/Discord-242629?logo=discord" alt="Discord"/></a>
    <a href="#vencord-automated-script"><img src="https://img.shields.io/github/downloads/caiostoduto/VideoGuardBypasser/vencord-index.ts?displayAssetName=false&logo=vencord&label=Downloads&labelColor=242629&color=242629" alt="Vencord downloads (since 19/12/2026)"/></a>
    <a href="#sunbird-discord-phoenix"><img src="https://img.shields.io/github/downloads/caiostoduto/VideoGuardBypasser/video-guard-bypasser.js?displayAssetName=false&style=flat&logo=data:image/svg%2bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAxMjAgMTIwIj4KICA8c3R5bGU+cGF0aHtzdHJva2U6IzFhMWExZX1jaXJjbGV7ZmlsbDojZThhMzNkfUBtZWRpYSAocHJlZmVycy1jb2xvci1zY2hlbWU6ZGFyayl7cGF0aHtzdHJva2U6I2YyZjJmMH1jaXJjbGV7ZmlsbDojZjJiMDRlfX08L3N0eWxlPgogIDxjaXJjbGUgY3g9Ijc0IiBjeT0iMzIiIHI9IjE2Ii8+CiAgPHBhdGggZD0iTTEzIDc5IEMgMzMgNTMsIDUxIDUzLCA2MyA3MSBDIDc1IDUzLCA5MiA1MSwgMTA4IDYzIiBmaWxsPSJub25lIiBzdHJva2Utd2lkdGg9IjciIHN0cm9rZS1saW5lY2FwPSJyb3VuZCIgc3Ryb2tlLWxpbmVqb2luPSJyb3VuZCIvPgo8L3N2Zz4K&label=Downloads&labelColor=242629&color=242629" alt="Sunbird downloads (since 19/12/2026)"/></a>
</p>

<p align="center"><strong>English</strong> · <a href="/docs/README.pt-BR.md">Português (Brasil)</a></p>

This repository lets Discord users in Brazil restore **Go Live** and **video chat** features<sup>[∗](https://discord.com/blog/a-letter-to-the-discord-community-in-brazil)</sup>, with support for both [Vencord](https://vencord.dev/) (Discord Desktop) and [Sunbird](https://sunbird.tools/) (Discord Phoenix). It does so by exploiting a vulnerability in Discord's location-based restriction policies.

> [!NOTE]
> This repository is intended purely for educational purposes.

<p align="center"><a href="#how-it-works">How it works</a> · <a href="#installation">Installation</a> · <a href="#settings">Settings</a></p>

## Compatibility

| Client | Mod | Support | Details |
| --- | --- | --- | --- |
| [Discord Desktop](https://discord.com/download) (Electron) | [Vencord](https://vencord.dev/) | Full | [Vencord documentation](/vencord/docs/README.en.md) |
| Discord Phoenix (native) | [Sunbird](https://sunbird.tools/) | Full *(all 6 desktop targets verified)* | [Sunbird documentation](/sunbird/docs/README.en.md) |
| [Vesktop](https://vesktop.dev/) / [Browser](https://discord.com/app) | [Vencord](https://vencord.dev/) | Partial *(see [issue #1](https://github.com/caiostoduto/VideoGuardBypasser/issues/1))* | [Vencord documentation](/vencord/docs/README.en.md) |

## How it works

The restriction imposed by Discord consists of two independent layers:

### Client-side

When the client starts, Discord evaluates an experiment flag (`2026-08-video-guard`<sup>[∗](https://github.com/EduardoVasconceloss/StreamFix/blob/4ab98977fa15e6c841106ef40b89c5034938a02d/streamFix/tunnel/trava.ts#L24)</sup>) based on your location. When active, the UI disables the camera and screen-share buttons and hides other people's streams. Because this code runs locally, the plugin disables this UI gate on the client.

### Server-side

When you join a voice call or watch a stream on Discord Desktop, the client opens a secure WebSocket to the media server (`*.discord.media`), discovers its public IPv4 address via UDP IP Discovery, and sends that IP and port to the server in the `SELECT_PROTOCOL` frame (opcode `1`). The media server uses this client-reported address to infer your location and enforce video restrictions.

This is a classic input-validation flaw ([CWE-20](https://cwe.mitre.org/data/definitions/20.html)): the server trusts client-supplied data without verifying it. The plugin intercepts outgoing `SELECT_PROTOCOL` payloads (`udp`) and replaces the IPv4 address and port with random values from non-restricted ranges.

> [!TIP]
> For client-specific interception internals, manual installation, and building from source, see the [Vencord documentation](/vencord/docs/README.en.md) or the [Sunbird documentation](/sunbird/docs/README.en.md).

## Installation

> [!WARNING]
> Using this plugin may violate [Discord's Terms of Service](https://discord.com/terms). Use it at your own risk.

### Vencord (automated script)

Because Vencord _userplugins_ must be compiled as part of Vencord's source tree, an interactive script automates the entire process using assets from the latest [GitHub Release](https://github.com/caiostoduto/VideoGuardBypasser/releases/latest) (with SHA-256 verification).

<details closed>
<summary>What the script does</summary>

1. Checks prerequisites (`git` and `curl`/`wget`)
2. (Windows) Installs `git` via `winget` if missing
3. Installs Node.js LTS and pnpm locally if missing or outdated
4. Downloads the plugin from the latest Release and verifies its SHA-256
5. Builds Vencord with the plugin
6. (Discord Desktop) Injects Vencord into Discord
</details>

#### Windows (PowerShell)

Open a PowerShell window and run:

```powershell
irm https://github.com/caiostoduto/VideoGuardBypasser/releases/latest/download/install.ps1 | iex
```

<details closed>
<summary>Specify the Vencord installation directory</summary>

```powershell
$installer = irm 'https://github.com/caiostoduto/VideoGuardBypasser/releases/latest/download/install.ps1'
& ([scriptblock]::Create($installer)) -VencordDir "$HOME\Vencord"
```
</details>

#### Linux / macOS

Prerequisites: `git` and `curl` or `wget`.

```sh
curl -fsSL https://github.com/caiostoduto/VideoGuardBypasser/releases/latest/download/install.sh | bash
```

<details closed>
<summary>Specify the Vencord installation directory</summary>

```sh
curl -fsSL https://github.com/caiostoduto/VideoGuardBypasser/releases/latest/download/install.sh \
  | bash -s -- --vencord-dir "$HOME/Vencord"
```
</details>

After installation, restart Discord. On Discord Desktop, you may need to run the command again after a Discord update<sup>[∗](https://www.reddit.com/r/VencordHelp/comments/1w44ddj/issues_after_every_discord_update/)</sup>. For manual installation, see the [Vencord documentation](/vencord/docs/README.en.md).

---

### Sunbird (Discord Phoenix)

Sunbird natively supports GitHub Release plugin repositories (including automatic updates):

1. In Discord Phoenix (with [Sunbird](https://sunbird.tools/) installed), open **Settings → Sunbird → Plugins → Repositories**.
2. Add the repository:
   ```
   caiostoduto/VideoGuardBypasser
   ```
3. Find **video-guard-bypasser** in the catalog and click **Install**.
4. Accept Sunbird's native-code permission prompt when asked — Sunbird automatically downloads, SHA-256 verifies, and caches the native library for your OS/CPU.
5. If you enabled the plugin mid-session and Go Live / camera is still blocked, restart Discord Phoenix once so the `2026-08-video-guard` experiment interception runs on startup.

For building from source, local testing without HTTPS hosting, and Rust native library internals, see the [Sunbird documentation](/sunbird/docs/README.en.md).

## Settings

| Setting | Default value | Description |
| --- | --- | --- |
| **Subnets** | `190.98.192.0/18` | IPv4 ranges in CIDR notation, separated by spaces. |
| **Port range** | `10000-20000` | Inclusive range in `min-max` format; both ports must be between `1024` and `65535`. |

If either setting is invalid, the plugin shows an error notice and skips rewriting the address/port until fixed (no silent fallback). The Sunbird plugin includes additional settings (CPU architecture, custom native URL/SHA-256, and a hook status button) documented in the [Sunbird documentation](/sunbird/docs/README.en.md#settings).
