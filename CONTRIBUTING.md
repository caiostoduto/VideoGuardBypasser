# Contributing to VideoGuardBypasser

Thank you for your interest in contributing to **VideoGuardBypasser**! This guide covers the repository structure, local development workflows, code conventions, and verification steps.

## Prerequisites

Depending on which part of the project you are working on, you will need:

- **Node.js 24+** & **pnpm** (scripts run natively on Node 24+ with zero runtime dependencies; `pnpm` installs `typescript` and `@types/node` for local type-checking)
- **Rust toolchain (edition 2024)** — for `sunbird/native/`
- **Git**
- **Optional linters/checkers**: `shellcheck` and PowerShell (`pwsh`)

## Repository Structure

| Path | Description |
| --- | --- |
| `vencord/index.ts` | Vencord userplugin for Discord Desktop (Electron) |
| `vencord/vencord.d.ts` | Minimal ambient Vencord types for standalone IDE/type checking |
| `sunbird/video-guard-bypasser.ts` | Sunbird JS plugin for Discord Phoenix (stripped to `.js` at build time) |
| `sunbird/phoenix.d.ts` | Sunbird `phoenix` API type definitions |
| `sunbird/native/` | Rust `cdylib` that locates and hooks `SelectProtocol` UDP in Discord Phoenix |
| `installer/sh/` & `installer/ps1/` | Modular Bash and PowerShell installer sources bundled at release time |
| `install.sh` & `install.ps1` | Deprecated root stubs redirecting legacy raw GitHub URLs to Releases (do not edit for installer features) |
| `scripts/` | Zero-dependency Node 24+ scripts for releasing, local Sunbird dev, and installer testing |
| `docs/`, `vencord/docs/`, `sunbird/docs/` | Bilingual documentation (`en` and `pt-BR`; root `README.md` symlinks to `docs/README.pt-BR.md`) |

## Development Workflows

### Vencord Plugin (`vencord/`)

Because Vencord userplugins are compiled as part of Vencord's source tree:

1. Clone [Vendicated/Vencord](https://github.com/Vendicated/Vencord) and run `pnpm install --frozen-lockfile`.
2. Copy (or symlink) `vencord/index.ts` to `<Vencord>/src/userplugins/videoGuardBypasser/index.ts`.
3. Run `pnpm test:ts` and `pnpm build` inside your Vencord checkout to verify types and bundling.

Keep `vencord/index.ts` self-contained (no local imports outside Vencord's `@api/*`, `@utils/*`, and `@webpack/*` aliases) and keep the `2026-08-video-guard` bypass strictly in memory.

### Sunbird Plugin & Native Library (`sunbird/`)

`scripts/dev-sunbird.ts` automates the full local development loop without needing HTTPS hosting:

```sh
node scripts/dev-sunbird.ts            # builds sunbird/native, caches <sha256>.<ext>, emits dist/video-guard-bypasser.js
node scripts/dev-sunbird.ts --install  # also copies video-guard-bypasser.js into Sunbird's plugins/ directory
```

If you have a local Sunbird checkout at `../sunbird` (or pass `--sunbird-path <path>`), `dev-sunbird.ts` automatically patches `phoenix-hook` and `phoenix-sigs` to use your local checkout.

To verify the Rust binary locator offline against any Discord Phoenix desktop binary (Windows PE64, Linux ELF, or macOS Mach-O):

```sh
cargo run --release --features offline --manifest-path sunbird/native/Cargo.toml --bin check-binary -- <path-to-discord-binary>
```

### Installers (`installer/`)

Edit the numbered modules in `installer/sh/` and `installer/ps1/` rather than root `install.sh`/`install.ps1`. Bundle them into `dist/` with:

```sh
node scripts/build-release.ts --tag v0.0.0-dev --out dist
```

Run the automated Bash installer error-handling test suite (tests missing tools, bad repos, 404s, SHA-256 mismatches, non-TTY handling, and build failures in a temporary directory without touching `~/Vencord`):

```sh
node scripts/test-installer.ts --lang en
node scripts/test-installer.ts --lang pt
```

## Coding Conventions

- **Formatting**: Follow [.editorconfig](.editorconfig) (4-space indentation for code, 2-space for YAML/JSON/Markdown, LF line endings, UTF-8).
- **Zero-dependency TypeScript**: Scripts in `scripts/` and `sunbird/video-guard-bypasser.ts` rely on Node 24+ type stripping (`mode: "strip"`). Avoid TypeScript syntax that requires emit/transforms (e.g., `enum`, `namespace`, parameter properties, decorators).
- **No silent config fallback**: Invalid `Subnets` or `Port range` values must show a deduplicated error notification/toast and pause spoofing rather than falling back to defaults.
- **Bilingual support (`en` & `pt-BR`)**: Keep user-facing strings (plugins, installers) and documentation (`README.en.md` and `README.pt-BR.md`) updated in both languages.
- **License**: All contributions are licensed under **GPL-3.0-or-later** (see [LICENSE](LICENSE)).

## Verification Checklist

Before opening a pull request, run the checks matching CI (`.github/workflows/verify-vencord.yml` and `.github/workflows/verify-sunbird.yml`):

```sh
# Rust unit tests & offline binary check
cargo test --manifest-path sunbird/native/Cargo.toml
cargo check --manifest-path sunbird/native/Cargo.toml --features offline --bins

# Release packaging & asset validation
node scripts/build-release.ts --tag v0.0.0-ci --out /tmp/vgb-ci
bash -n /tmp/vgb-ci/install.sh
shellcheck -s bash -S warning /tmp/vgb-ci/install.sh
node --check /tmp/vgb-ci/video-guard-bypasser.js
(cd /tmp/vgb-ci && shasum -a 256 -c SHA256SUMS.txt)

# TypeScript type checks (run `pnpm install` once first)
pnpm typecheck

# Verify sunbird/phoenix.d.ts matches the pinned Sunbird commit
pnpm sync:types --check
```

If you changed `installer/ps1/`, also validate syntax with PowerShell:

```powershell
$errors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile("dist/install.ps1", [ref]$null, [ref]$errors)
if ($errors.Count -gt 0) { $errors | ForEach-Object { Write-Error $_.ToString() }; exit 1 }
```

## Commits & Pull Requests

- Use **Conventional Commits** for commit messages and PR titles (e.g., `fix(sunbird): ...`, `feat(vencord): ...`, `fix(installer): ...`, `docs: ...`).
- Keep PRs focused on a single concern and describe what you tested (including target OS/architecture for native changes).
- For bug reports or feature requests, use the repository's issue templates in `.github/ISSUE_TEMPLATE/`.
