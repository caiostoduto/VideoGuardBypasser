#!/usr/bin/env node
// One-command local Sunbird dev helper (runs natively on Node 24+).
//
// 1. Builds `sunbird/native` in release mode
// 2. Copies `<sha256>.<ext>` into Sunbird's local `native/` cache (zero HTTPS hosting needed)
// 3. Strips `sunbird/video-guard-bypasser.ts` -> `dist/video-guard-bypasser.js` with the
//    current platform's local URL + SHA-256 pre-baked
// 4. Optionally copies the JS plugin directly into Sunbird's `plugins/` folder (`--install`)
//
// Usage:
//   node scripts/dev-sunbird.ts [--install] [--sunbird-path ~/dev/sunbird]

import { spawnSync } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import {
    buildSunbirdPlugin,
    NATIVE_TARGETS,
    ROOT,
    sha256File,
    type NativeArtifact,
} from "./build-release.ts";

interface HostTarget {
    key: string;
    cargoOutput: string;
    ext: string;
    sunbirdHome: string;
}

function detectHost(): HostTarget {
    const arch = process.arch === "arm64" ? "arm64" : process.arch === "x64" ? "x86_64" : null;
    if (!arch) throw new Error(`Unsupported CPU architecture: ${process.arch}`);

    if (process.platform === "darwin") {
        const dataDir =
            process.env.LIBDISCORD_DATA_DIR ||
            join(homedir(), "Library", "Application Support", "libdiscord");
        return {
            key: `macos-${arch}`,
            cargoOutput: "libvideo_guard_bypasser_native.dylib",
            ext: "dylib",
            sunbirdHome: join(dataDir, "sunbird"),
        };
    }

    if (process.platform === "linux") {
        const xdg = process.env.XDG_DATA_HOME || join(homedir(), ".local", "share");
        const dataDir = process.env.LIBDISCORD_DATA_DIR || join(xdg, "discord-phoenix");
        return {
            key: `linux-${arch}`,
            cargoOutput: "libvideo_guard_bypasser_native.so",
            ext: "so",
            sunbirdHome: join(dataDir, "sunbird"),
        };
    }

    if (process.platform === "win32") {
        const localAppData = process.env.LOCALAPPDATA || join(homedir(), "AppData", "Local");
        return {
            key: `windows-${arch}`,
            cargoOutput: "video_guard_bypasser_native.dll",
            ext: "dll",
            sunbirdHome: join(localAppData, "DiscordPhoenix", "sunbird"),
        };
    }

    throw new Error(`Unsupported OS: ${process.platform}`);
}

function main(): void {
    const argv = process.argv.slice(2);
    let installPlugin = false;
    let localSunbird = "";

    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i];
        if (arg === "--install") installPlugin = true;
        else if (arg === "--sunbird-path" && argv[i + 1]) localSunbird = resolve(argv[++i]);
        else if (arg.startsWith("--sunbird-path=")) localSunbird = resolve(arg.slice(15));
        else throw new Error(`Unknown argument: ${arg}`);
    }

    // Auto-detect sibling ~/dev/sunbird checkout to skip git fetch during local dev if present.
    if (!localSunbird) {
        const sibling = resolve(ROOT, "..", "sunbird");
        if (existsSync(join(sibling, "crates", "sigs", "Cargo.toml"))) {
            localSunbird = sibling;
        }
    }

    const host = detectHost();
    const manifestPath = join(ROOT, "sunbird", "native", "Cargo.toml");
    const cargoArgs = ["build", "--release", "--manifest-path", manifestPath];
    if (localSunbird) {
        cargoArgs.push(
            "--config",
            `patch."https://github.com/sunbird-tools/sunbird.git".phoenix-hook.path=${JSON.stringify(join(localSunbird, "crates", "hook"))}`,
            "--config",
            `patch."https://github.com/sunbird-tools/sunbird.git".phoenix-sigs.path=${JSON.stringify(join(localSunbird, "crates", "sigs"))}`
        );
    }

    console.log(`Building sunbird/native (${host.key})...`);
    const build = spawnSync("cargo", cargoArgs, { stdio: "inherit" });
    if (build.status !== 0) {
        process.exit(build.status ?? 1);
    }

    const builtLib = join(ROOT, "sunbird", "native", "target", "release", host.cargoOutput);
    if (!existsSync(builtLib)) {
        throw new Error(`Expected compiled library not found at ${builtLib}`);
    }

    const sha256 = sha256File(builtLib);
    const nativeCacheDir = join(host.sunbirdHome, "native");
    mkdirSync(nativeCacheDir, { recursive: true });
    const cachedLib = join(nativeCacheDir, `${sha256}.${host.ext}`);
    copyFileSync(builtLib, cachedLib);

    const nativeBuilds: Record<string, NativeArtifact> = {};
    for (const [key] of NATIVE_TARGETS) {
        nativeBuilds[key] =
            key === host.key
                ? { url: `https://local.invalid/video-guard-bypasser-${host.key}.${host.ext}`, sha256 }
                : { url: "", sha256: "" };
    }

    const distDir = join(ROOT, "dist");
    mkdirSync(distDir, { recursive: true });
    const jsOut = join(distDir, "video-guard-bypasser.js");
    const jsContent = buildSunbirdPlugin(
        join(ROOT, "sunbird", "video-guard-bypasser.ts"),
        "0.0.0-dev",
        nativeBuilds
    );
    writeFileSync(jsOut, jsContent, "utf8");

    if (installPlugin) {
        const pluginsDir = join(host.sunbirdHome, "plugins");
        mkdirSync(pluginsDir, { recursive: true });
        const installedJs = join(pluginsDir, "video-guard-bypasser.js");
        copyFileSync(jsOut, installedJs);
        console.log(`Installed plugin:  ${installedJs}`);
    }

    console.log(`Cached native lib: ${cachedLib}`);
    console.log(`SHA-256:           ${sha256}`);
    console.log(`Built JS plugin:   ${jsOut}`);
    if (!installPlugin) {
        console.log("Tip: pass --install to copy video-guard-bypasser.js straight into Sunbird's plugins/ folder.");
    }
}

main();
