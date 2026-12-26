#!/usr/bin/env node
// Syncs `sunbird/phoenix.d.ts` from Sunbird (defaults to `main` on GitHub, or
// from a local Sunbird checkout with `--local` / `--sunbird-path`).
//
// Usage:
//   node scripts/sync-types.ts [--check] [--local | --sunbird-path <path> | --rev <ref>]

import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { ROOT } from "./build-release.ts";

const TARGET_DTS = join(ROOT, "sunbird", "phoenix.d.ts");
const SUNBIRD_DTS_REL = join("crates", "runtime", "phoenix.d.ts");
const DEFAULT_REV = "main";

interface Options {
    check: boolean;
    local: boolean;
    sunbirdPath: string;
    rev: string;
}

function parseArgs(argv: readonly string[]): Options {
    const opts: Options = { check: false, local: false, sunbirdPath: "", rev: DEFAULT_REV };
    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i];
        if (arg === "--") continue;
        if (arg === "--check") opts.check = true;
        else if (arg === "--local") opts.local = true;
        else if (arg === "--sunbird-path" && argv[i + 1]) opts.sunbirdPath = resolve(argv[++i]);
        else if (arg.startsWith("--sunbird-path=")) opts.sunbirdPath = resolve(arg.slice(15));
        else if (arg === "--rev" && argv[i + 1]) opts.rev = argv[++i];
        else if (arg.startsWith("--rev=")) opts.rev = arg.slice(6);
        else throw new Error(`Unknown argument: ${arg}`);
    }
    return opts;
}

async function fetchContent(opts: Options): Promise<{ source: string; content: string }> {
    if (opts.sunbirdPath || opts.local) {
        const dir = opts.sunbirdPath || resolve(ROOT, "..", "sunbird");
        const localFile = join(dir, SUNBIRD_DTS_REL);
        if (!existsSync(localFile)) {
            throw new Error(`Local phoenix.d.ts not found at ${localFile}`);
        }
        return { source: localFile, content: readFileSync(localFile, "utf8") };
    }

    const url = `https://raw.githubusercontent.com/sunbird-tools/sunbird/${opts.rev}/crates/runtime/phoenix.d.ts`;
    const res = await fetch(url);
    if (!res.ok) {
        throw new Error(`Failed to fetch ${url} (HTTP ${res.status} ${res.statusText})`);
    }
    return { source: url, content: await res.text() };
}

async function main(): Promise<void> {
    const opts = parseArgs(process.argv.slice(2));
    const { source, content } = await fetchContent(opts);
    const normalized = content.replace(/\r\n/g, "\n");
    const current = existsSync(TARGET_DTS)
        ? readFileSync(TARGET_DTS, "utf8").replace(/\r\n/g, "\n")
        : "";

    if (opts.check) {
        if (current !== normalized) {
            console.error(`sunbird/phoenix.d.ts is out of sync with ${source}`);
            console.error("Run `pnpm sync:types` to update it.");
            process.exit(1);
        }
        console.log(`sunbird/phoenix.d.ts is up to date (${source}).`);
        return;
    }

    if (current === normalized) {
        console.log(`sunbird/phoenix.d.ts is already up to date (${source}).`);
        return;
    }

    writeFileSync(TARGET_DTS, normalized, "utf8");
    console.log(`Updated sunbird/phoenix.d.ts from ${source}.`);
}

await main();
