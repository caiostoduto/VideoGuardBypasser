#!/usr/bin/env node
// Local Sunbird dev helper (runs natively on Node 24+).
//
// 1. Strips `sunbird/video-guard-bypasser.ts` -> `dist/video-guard-bypasser.js`
// 2. Optionally copies the JS plugin directly into Sunbird's `plugins/` folder (`--install`)
//
// Usage:
//   node scripts/dev-sunbird.ts [--install] [--plugins-dir <path>]

import { copyFileSync, mkdirSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import { buildSunbirdPlugin, ROOT } from "./build-release.ts";

function defaultPluginsDir(): string {
    if (process.platform === "darwin") {
        const dataDir =
            process.env.LIBDISCORD_DATA_DIR ||
            join(homedir(), "Library", "Application Support", "libdiscord");
        return join(dataDir, "sunbird", "plugins");
    }

    if (process.platform === "linux") {
        const xdg = process.env.XDG_DATA_HOME || join(homedir(), ".local", "share");
        const dataDir = process.env.LIBDISCORD_DATA_DIR || join(xdg, "discord-phoenix");
        return join(dataDir, "sunbird", "plugins");
    }

    if (process.platform === "win32") {
        const localAppData = process.env.LOCALAPPDATA || join(homedir(), "AppData", "Local");
        return join(localAppData, "DiscordPhoenix", "sunbird", "plugins");
    }

    throw new Error(`Unsupported OS: ${process.platform}`);
}

function main(): void {
    const argv = process.argv.slice(2);
    let installPlugin = false;
    let pluginsDir = "";

    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i];
        if (arg === "--") continue;
        if (arg === "--install") installPlugin = true;
        else if (arg === "--plugins-dir" && argv[i + 1]) pluginsDir = resolve(argv[++i]);
        else if (arg.startsWith("--plugins-dir=")) pluginsDir = resolve(arg.slice(14));
        else throw new Error(`Unknown argument: ${arg}`);
    }

    const distDir = join(ROOT, "dist");
    mkdirSync(distDir, { recursive: true });
    const jsOut = join(distDir, "video-guard-bypasser.js");
    const jsContent = buildSunbirdPlugin(
        join(ROOT, "sunbird", "video-guard-bypasser.ts"),
        "0.0.0-dev"
    );
    writeFileSync(jsOut, jsContent, "utf8");

    console.log(`Built JS plugin: ${jsOut}`);

    if (installPlugin) {
        const targetDir = pluginsDir || defaultPluginsDir();
        mkdirSync(targetDir, { recursive: true });
        const installedJs = join(targetDir, "video-guard-bypasser.js");
        copyFileSync(jsOut, installedJs);
        console.log(`Installed plugin: ${installedJs}`);
    } else {
        console.log("Tip: pass --install to copy video-guard-bypasser.js straight into Sunbird's plugins/ folder.");
    }
}

main();
