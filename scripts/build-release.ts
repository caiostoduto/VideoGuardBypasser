#!/usr/bin/env node
// Zero-dependency release packager for VideoGuardBypasser (runs natively on Node 24+).
//
// Usage:
//   node scripts/build-release.ts --tag v1.0.0 [--native-dir artifacts] [--require-native] [--out dist] [--repo owner/repo]

import { createHash } from "node:crypto";
import {
    chmodSync,
    copyFileSync,
    existsSync,
    mkdirSync,
    readdirSync,
    readFileSync,
    writeFileSync,
} from "node:fs";
import { stripTypeScriptTypes } from "node:module";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

interface BuildOptions {
    tag: string;
    repo: string;
    nativeDir: string;
    requireNative: boolean;
    outDir: string;
}

export interface NativeArtifact {
    url: string;
    sha256: string;
}

interface ExternalPluginEntry {
    name: string;
    description: string;
    warning: string;
    platform: string;
    format: "js" | "wasm";
    url: string;
    sha256: string;
}

export const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");

export const NATIVE_TARGETS: readonly (readonly [key: string, filename: string])[] = [
    ["windows-x86_64", "video-guard-bypasser-windows-x86_64.dll"],
    ["windows-arm64", "video-guard-bypasser-windows-arm64.dll"],
    ["linux-x86_64", "video-guard-bypasser-linux-x86_64.so"],
    ["linux-arm64", "video-guard-bypasser-linux-arm64.so"],
    ["macos-arm64", "video-guard-bypasser-macos-arm64.dylib"],
    ["macos-x86_64", "video-guard-bypasser-macos-x86_64.dylib"],
];

function parseArgs(argv: readonly string[]): BuildOptions {
    const opts: BuildOptions = {
        tag: "",
        repo: "caiostoduto/VideoGuardBypasser",
        nativeDir: "",
        requireNative: false,
        outDir: join(ROOT, "dist"),
    };

    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i];
        if (arg === "--tag" && argv[i + 1]) opts.tag = argv[++i];
        else if (arg.startsWith("--tag=")) opts.tag = arg.slice(6);
        else if (arg === "--repo" && argv[i + 1]) opts.repo = argv[++i];
        else if (arg.startsWith("--repo=")) opts.repo = arg.slice(7);
        else if (arg === "--native-dir" && argv[i + 1]) opts.nativeDir = resolve(argv[++i]);
        else if (arg.startsWith("--native-dir=")) opts.nativeDir = resolve(arg.slice(13));
        else if (arg === "--require-native") opts.requireNative = true;
        else if (arg === "--out" && argv[i + 1]) opts.outDir = resolve(argv[++i]);
        else if (arg.startsWith("--out=")) opts.outDir = resolve(arg.slice(6));
        else throw new Error(`Unknown argument: ${arg}`);
    }

    if (!opts.tag) {
        throw new Error("Missing required --tag <tag> argument (e.g. --tag v1.0.0)");
    }
    return opts;
}

export function sha256Buffer(buf: Buffer): string {
    return createHash("sha256").update(buf).digest("hex");
}

export function sha256File(filePath: string): string {
    return sha256Buffer(readFileSync(filePath));
}

function bundleModules(
    dirPath: string,
    ext: string,
    replacements: Record<string, string>,
): string {
    const files = readdirSync(dirPath)
        .filter((f) => f.endsWith(ext))
        .sort();
    if (files.length === 0) {
        throw new Error(`No ${ext} modules found in ${dirPath}`);
    }

    const parts = files.map((file) =>
        readFileSync(join(dirPath, file), "utf8")
            .replace(/^\uFEFF/, "")
            .replace(/\r\n/g, "\n")
            .trimEnd()
    );
    let output = `${parts.join("\n\n")}\n`;

    for (const [token, value] of Object.entries(replacements)) {
        output = output.split(token).join(value);
    }

    const leftover = output.match(/__(?:RELEASE_TAG|PLUGIN_URL|PLUGIN_SHA256)__/g);
    if (leftover) {
        throw new Error(`Unreplaced placeholder(s) in ${dirPath}: ${leftover.join(", ")}`);
    }

    return output;
}

/**
 * Strips TypeScript annotations from `sunbird/video-guard-bypasser.ts` using Node's
 * built-in `stripTypeScriptTypes`, injects `@version` and `NATIVE_BUILDS`, and cleans
 * up trailing whitespace left by erased declarations while preserving `// @` headers.
 */
export function buildSunbirdPlugin(
    srcPath: string,
    version: string,
    nativeBuilds: Record<string, NativeArtifact>,
): string {
    let tsSource = readFileSync(srcPath, "utf8").replace(/\r\n/g, "\n");

    const versionRe = /^\/\/ @version .+$/m;
    if (!versionRe.test(tsSource)) {
        throw new Error(`Missing // @version header in ${srcPath}`);
    }
    tsSource = tsSource.replace(versionRe, `// @version ${version}`);

    const buildsRe = /const NATIVE_BUILDS(?:\s*:[^=]+)?\s*=\s*\{[\s\S]*?\n\};/;
    if (!buildsRe.test(tsSource)) {
        throw new Error(`Missing NATIVE_BUILDS block in ${srcPath}`);
    }

    const lines = Object.entries(nativeBuilds).map(
        ([key, { url, sha256 }]) =>
            `    ${JSON.stringify(key)}: { url: ${JSON.stringify(url)}, sha256: ${JSON.stringify(sha256)} },`
    );
    tsSource = tsSource.replace(
        buildsRe,
        `const NATIVE_BUILDS: Record<string, NativeArtifact> = {\n${lines.join("\n")}\n};`
    );

    const stripped = stripTypeScriptTypes(tsSource, { mode: "strip" });
    return (
        stripped
            .split("\n")
            .map((line) => line.trimEnd())
            .join("\n")
            .replace(/\n{3,}/g, "\n\n")
            .trimEnd() + "\n"
    );
}

function extractHeader(src: string, field: string): string {
    const re = new RegExp(`^// @${field}\\s+(.+)$`, "m");
    return src.match(re)?.[1]?.trim() ?? "";
}

function main(): void {
    const opts = parseArgs(process.argv.slice(2));
    const version = opts.tag.replace(/^v/, "");
    const baseUrl = `https://github.com/${opts.repo}/releases/download/${opts.tag}`;

    mkdirSync(opts.outDir, { recursive: true });

    // 1. Vencord plugin
    const vencordSrc = join(ROOT, "vencord", "index.ts");
    const vencordOut = join(opts.outDir, "vencord-index.ts");
    copyFileSync(vencordSrc, vencordOut);
    const vencordSha256 = sha256File(vencordOut);

    // 2. Bundled installers (install.sh & install.ps1)
    const installerTokens: Record<string, string> = {
        __RELEASE_TAG__: opts.tag,
        __PLUGIN_URL__: `${baseUrl}/vencord-index.ts`,
        __PLUGIN_SHA256__: vencordSha256,
    };

    const shOut = join(opts.outDir, "install.sh");
    writeFileSync(
        shOut,
        bundleModules(join(ROOT, "installer", "sh"), ".sh", installerTokens),
        "utf8",
    );
    chmodSync(shOut, 0o755);

    const ps1Out = join(opts.outDir, "install.ps1");
    // Prepend UTF-8 BOM so Windows PowerShell 5.1 decodes Unicode box/accent characters as UTF-8.
    writeFileSync(
        ps1Out,
        `\uFEFF${bundleModules(join(ROOT, "installer", "ps1"), ".ps1", installerTokens)}`,
        "utf8",
    );

    // 3. Sunbird native binaries (if --native-dir is supplied)
    const nativeBuilds: Record<string, NativeArtifact> = {};
    const missingNatives: string[] = [];
    let bundledNatives = 0;
    for (const [key, filename] of NATIVE_TARGETS) {
        const candidate = opts.nativeDir ? join(opts.nativeDir, filename) : "";
        if (candidate && existsSync(candidate)) {
            const dest = join(opts.outDir, filename);
            if (resolve(candidate) !== resolve(dest)) {
                copyFileSync(candidate, dest);
            }
            const sha256 = sha256File(dest);
            nativeBuilds[key] = { url: `${baseUrl}/${filename}`, sha256 };
            bundledNatives++;
        } else {
            missingNatives.push(`${key} (${filename})`);
            nativeBuilds[key] = { url: "", sha256: "" };
        }
    }

    if (opts.requireNative && missingNatives.length > 0) {
        throw new Error(
            `Missing required native binaries (${missingNatives.length}/${NATIVE_TARGETS.length}): ${missingNatives.join(", ")}`
        );
    }

    // 4. Sunbird JS plugin (stripped from TypeScript)
    const sunbirdSrc = join(ROOT, "sunbird", "video-guard-bypasser.ts");
    const sunbirdBuilt = buildSunbirdPlugin(sunbirdSrc, version, nativeBuilds);
    const sunbirdOut = join(opts.outDir, "video-guard-bypasser.js");
    writeFileSync(sunbirdOut, sunbirdBuilt, "utf8");
    const sunbirdSha256 = sha256Buffer(Buffer.from(sunbirdBuilt, "utf8"));

    // 5. Sunbird repository index (external.json — read by `owner/repo` in Sunbird Settings)
    const externalIndex: ExternalPluginEntry[] = [
        {
            name: "video-guard-bypasser",
            description: extractHeader(sunbirdBuilt, "description"),
            warning: "Using this plugin may violate Discord's Terms of Service. Use it at your own risk.",
            platform: extractHeader(sunbirdBuilt, "platform") || "desktop",
            format: "js",
            url: `${baseUrl}/video-guard-bypasser.js`,
            sha256: sunbirdSha256,
        },
    ];
    const externalOut = join(opts.outDir, "external.json");
    writeFileSync(externalOut, `${JSON.stringify(externalIndex, null, 2)}\n`, "utf8");

    // 6. SHA256SUMS.txt
    const files = readdirSync(opts.outDir)
        .filter((f) => f !== "SHA256SUMS.txt")
        .sort();
    const sums = files.map((f) => `${sha256File(join(opts.outDir, f))}  ${f}`);
    writeFileSync(join(opts.outDir, "SHA256SUMS.txt"), `${sums.join("\n")}\n`, "utf8");

    console.log(
        `Built release ${opts.tag} into ${opts.outDir} (${files.length} assets, ${bundledNatives}/${NATIVE_TARGETS.length} native binaries).`
    );
}

if (resolve(process.argv[1] ?? "") === fileURLToPath(import.meta.url)) {
    main();
}
