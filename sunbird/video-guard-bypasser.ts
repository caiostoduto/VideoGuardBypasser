// @description Educational PoC: disables the Video Guard screenshare gate and replaces the IPv4 address and port reported to the voice server.
// @version 1.0.0
// @author Caio Stoduto
// @platform desktop
// @permissions gateway discord native

/*
 * VideoGuardBypasser for Sunbird (Discord Phoenix)
 * Copyright (c) 2026 Caio Stoduto
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// ---------------------------------------------------------------------------
// Constants & types
// ---------------------------------------------------------------------------

const VIDEO_GUARD_EXPERIMENT = "2026-08-video-guard";
const DISABLED_VARIANT = -1;

const CIDR_PATTERN = /^(\d{1,3}(?:\.\d{1,3}){3})\/(\d{1,2})$/;
const PORT_RANGE_PATTERN = /^\s*(\d+)\s*-\s*(\d+)\s*$/;
const SHA256_PATTERN = /^[0-9a-f]{64}$/i;

const VALID_PORTS = { min: 1024, max: 65535 } as const;
const DEFAULT_SUBNETS = "190.98.192.0/18";
const DEFAULT_PORT_RANGE = "10000-20000";

const DEFAULT_LOCALE = "en";

interface NativeArtifact {
    url: string;
    sha256: string;
}

interface NativeStatus {
    hooked?: boolean;
    rewrites?: number;
    configValid?: boolean;
    error?: string | null;
}

interface SubnetInspection {
    validCount: number;
    invalid: string[];
}

const TRANSLATIONS = {
    en: {
        invalidSubnets: `No valid IPv4 CIDR subnets configured. Check the Subnets setting (default: ${DEFAULT_SUBNETS}).`,
        invalidPortRange: `Invalid port range. Use min-max with both ports from 1024 to 65535 (default: ${DEFAULT_PORT_RANGE}).`,
        nativeNotLoaded: "Native library is not loaded. Check logs in DevTools.",
        nativeNoResponse: "No response from native library.",
        statusHooked: (rewrites: number) => `SelectProtocol hooked (${rewrites} rewrites)`,
        statusHookedPaused: (rewrites: number) =>
            `SelectProtocol hooked (${rewrites} rewrites — paused: invalid config)`,
        statusNotHooked: (error?: string | null) => `Not hooked yet${error ? `: ${error}` : " (scanning...)"}`,
    },
    "pt-BR": {
        invalidSubnets: `Nenhuma sub-rede IPv4 CIDR válida configurada. Verifique a opção Subnets (padrão: ${DEFAULT_SUBNETS}).`,
        invalidPortRange: `Intervalo de portas inválido. Use mínimo-máximo com ambas entre 1024 e 65535 (padrão: ${DEFAULT_PORT_RANGE}).`,
        nativeNotLoaded: "Biblioteca nativa não carregada. Verifique os logs no DevTools.",
        nativeNoResponse: "Sem resposta da biblioteca nativa.",
        statusHooked: (rewrites: number) => `SelectProtocol interceptado (${rewrites} reescritas)`,
        statusHookedPaused: (rewrites: number) =>
            `SelectProtocol interceptado (${rewrites} reescritas — pausado: configuração inválida)`,
        statusNotHooked: (error?: string | null) => `Ainda não interceptado${error ? `: ${error}` : " (procurando...)"}`,
    },
} as const;

type Locale = keyof typeof TRANSLATIONS;
type TranslationTable = typeof TRANSLATIONS[typeof DEFAULT_LOCALE];
type TranslationKey = keyof TranslationTable;

// Release artifacts for the Rust cdylib in sunbird/native/.
// Populated automatically by scripts/build-release.ts during Releases, or
// overridden via Custom native library URL / SHA-256 in plugin settings.
const NATIVE_BUILDS: Record<string, NativeArtifact> = {
    "windows-x86_64": { url: "", sha256: "" },
    "windows-arm64": { url: "", sha256: "" },
    "linux-x86_64": { url: "", sha256: "" },
    "linux-arm64": { url: "", sha256: "" },
    "macos-arm64": { url: "", sha256: "" },
    "macos-x86_64": { url: "", sha256: "" },
};

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

let currentLocale: Locale = DEFAULT_LOCALE;
let nativeLibId: number | null = null;
let loadedArtifactKey: string | null = null;
let loadSeq = 0;
let loadQueue: Promise<void> = Promise.resolve();
let unloaded = false;
const lastReportedValue = new Map<string, string>();

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

const defaultArch = phoenix.platform === "macos" ? "arm64" : "x86_64";

const settings = phoenix.settings.define({
    restartNotice: {
        type: "notice",
        title: "First-time setup note",
        description:
            "If you enabled this plugin mid-session and Go Live / camera is still blocked, restart Discord Phoenix so the 2026-08-video-guard experiment interception runs on startup.",
    },
    subnets: {
        type: "text",
        title: "Subnets",
        description: `IPv4 subnets in CIDR notation, separated by spaces (default: ${DEFAULT_SUBNETS}).`,
        default: DEFAULT_SUBNETS,
        onChange() {
            syncNativeConfig();
        },
    },
    portRange: {
        type: "text",
        title: "Port range",
        description: `Inclusive port range in min-max format, 1024-65535 (default: ${DEFAULT_PORT_RANGE}).`,
        default: DEFAULT_PORT_RANGE,
        onChange() {
            syncNativeConfig();
        },
    },
    arch: {
        type: "select",
        title: "CPU architecture",
        description: "Architecture of your Discord Phoenix process (used to pick the native library).",
        options: [
            { value: "x86_64", label: "x86_64 (Intel / AMD)" },
            { value: "arm64", label: "arm64 (Apple Silicon / ARM)" },
        ],
        default: defaultArch,
        onChange() {
            void loadNative({ silentIfIncomplete: true });
        },
    },
    nativeUrl: {
        type: "text",
        title: "Custom native library URL (optional)",
        description: "HTTPS URL to video_guard_bypasser_native (.dylib / .so / .dll). Overrides the built-in release URL.",
        default: "",
        onChange() {
            void loadNative({ silentIfIncomplete: true });
        },
    },
    nativeSha256: {
        type: "text",
        title: "Custom native library SHA-256 (optional)",
        description: "64-character hex SHA-256 checksum matching the custom native library URL.",
        default: "",
        onChange() {
            void loadNative({ silentIfIncomplete: true });
        },
    },
    checkStatus: {
        type: "button",
        title: "Check native hook status",
        description: "Displays whether the SelectProtocol UDP hook is active and how many times it rewrote an endpoint.",
        onPress() {
            if (nativeLibId === null || !phoenix.native) {
                phoenix.ui.toast(t("nativeNotLoaded"));
                return;
            }
            const raw = phoenix.native.call(nativeLibId, "vgb_status");
            if (!raw) {
                phoenix.ui.toast(t("nativeNoResponse"));
                return;
            }
            try {
                const status = JSON.parse(raw) as NativeStatus;
                if (status.hooked) {
                    const msg =
                        status.configValid === false
                            ? t("statusHookedPaused", status.rewrites ?? 0)
                            : t("statusHooked", status.rewrites ?? 0);
                    phoenix.ui.toast(msg);
                } else {
                    phoenix.ui.toast(t("statusNotHooked", status.error));
                }
            } catch {
                phoenix.ui.toast(raw);
            }
        },
    },
});

// ---------------------------------------------------------------------------
// Localization & config error reporting
// ---------------------------------------------------------------------------

function resolveLocale(raw?: string | null): Locale {
    if (!raw) return DEFAULT_LOCALE;
    const normalized = String(raw).replace("_", "-").toLowerCase();
    const locales = Object.keys(TRANSLATIONS) as Locale[];

    const exact = locales.find((locale) => locale.toLowerCase() === normalized);
    if (exact) return exact;

    const language = normalized.split("-")[0];
    return locales.find((locale) => locale.toLowerCase().split("-")[0] === language) ?? DEFAULT_LOCALE;
}

function t<K extends TranslationKey>(
    key: K,
    ...args: TranslationTable[K] extends (...params: infer P) => string ? P : []
): string {
    const table = TRANSLATIONS[currentLocale] ?? TRANSLATIONS[DEFAULT_LOCALE];
    const entry = table[key] ?? TRANSLATIONS[DEFAULT_LOCALE][key];
    return typeof entry === "function"
        ? (entry as (...params: unknown[]) => string)(...args)
        : (entry as string);
}

function reportConfigError(setting: string, value: string, key: "invalidSubnets" | "invalidPortRange"): void {
    if (lastReportedValue.get(setting) === value) return;
    lastReportedValue.set(setting, value);
    phoenix.ui.toast(t(key));
}

function clearConfigError(setting: string): void {
    lastReportedValue.delete(setting);
}

// ---------------------------------------------------------------------------
// CIDR & port validation
// ---------------------------------------------------------------------------

function isValidCidr(cidr: string): boolean {
    const match = cidr.match(CIDR_PATTERN);
    if (!match) return false;
    const octets = match[1].split(".").map(Number);
    const prefix = Number(match[2]);
    return !octets.some((o) => o > 255) && prefix <= 32;
}

function inspectSubnets(input: string): SubnetInspection {
    const tokens = input.trim().split(/\s+/).filter(Boolean);
    let validCount = 0;
    const invalid: string[] = [];

    for (const token of tokens) {
        if (isValidCidr(token)) {
            validCount++;
        } else {
            invalid.push(token);
        }
    }

    return { validCount, invalid };
}

function isValidPort(port: number): boolean {
    return port >= VALID_PORTS.min && port <= VALID_PORTS.max;
}

function isValidPortRange(input: string): boolean {
    const match = input.match(PORT_RANGE_PATTERN);
    if (!match) return false;
    return isValidPort(Number(match[1])) && isValidPort(Number(match[2]));
}

// ---------------------------------------------------------------------------
// MurmurHash3_x86_32 (matches Discord's experiment name hashing)
// ---------------------------------------------------------------------------

function murmur3_32(key: string, seed = 0): number {
    let h1 = seed >>> 0;
    const len = key.length;
    const nblocks = len >> 2;

    for (let i = 0; i < nblocks; i++) {
        const idx = i * 4;
        let k1 =
            (key.charCodeAt(idx) & 0xff) |
            ((key.charCodeAt(idx + 1) & 0xff) << 8) |
            ((key.charCodeAt(idx + 2) & 0xff) << 16) |
            ((key.charCodeAt(idx + 3) & 0xff) << 24);

        k1 = Math.imul(k1, 0xcc9e2d51);
        k1 = (k1 << 15) | (k1 >>> 17);
        k1 = Math.imul(k1, 0x1b873593);

        h1 ^= k1;
        h1 = (h1 << 13) | (h1 >>> 19);
        h1 = (Math.imul(h1, 5) + 0xe6546b64) >>> 0;
    }

    let k1 = 0;
    const tail = nblocks * 4;
    switch (len & 3) {
        case 3:
            k1 ^= (key.charCodeAt(tail + 2) & 0xff) << 16;
        // falls through
        case 2:
            k1 ^= (key.charCodeAt(tail + 1) & 0xff) << 8;
        // falls through
        case 1:
            k1 ^= key.charCodeAt(tail) & 0xff;
            k1 = Math.imul(k1, 0xcc9e2d51);
            k1 = (k1 << 15) | (k1 >>> 17);
            k1 = Math.imul(k1, 0x1b873593);
            h1 ^= k1;
    }

    h1 ^= len;
    h1 ^= h1 >>> 16;
    h1 = Math.imul(h1, 0x85ebca6b);
    h1 ^= h1 >>> 13;
    h1 = Math.imul(h1, 0xc2b2ae35);
    h1 ^= h1 >>> 16;

    return h1 >>> 0;
}

const VIDEO_GUARD_HASH_UINT = murmur3_32(VIDEO_GUARD_EXPERIMENT);
const VIDEO_GUARD_HASH_INT = VIDEO_GUARD_HASH_UINT | 0;
const VIDEO_GUARD_HASH_STR = String(VIDEO_GUARD_HASH_UINT);
const VIDEO_GUARD_HASH_INT_STR = String(VIDEO_GUARD_HASH_INT);

const MAX_APEX_DEPTH = 6;
const APEX_CONTAINER_KEYS = ["assignments", "evaluations", "installation", "user"] as const;

// ---------------------------------------------------------------------------
// Experiment gate interception (client-side)
// ---------------------------------------------------------------------------

function matchesVideoGuardId(id: unknown): boolean {
    return (
        id === VIDEO_GUARD_HASH_UINT ||
        id === VIDEO_GUARD_HASH_INT ||
        id === VIDEO_GUARD_HASH_STR ||
        id === VIDEO_GUARD_HASH_INT_STR ||
        id === VIDEO_GUARD_EXPERIMENT
    );
}

function stripVideoGuardFromApex(node: unknown, depth = 0): boolean {
    if (!node || typeof node !== "object" || depth > MAX_APEX_DEPTH) return false;
    let changed = false;

    if (Array.isArray(node)) {
        for (let i = node.length - 1; i >= 0; i--) {
            const entry = node[i];
            if (Array.isArray(entry) && matchesVideoGuardId(entry[0])) {
                node.splice(i, 1);
                changed = true;
                continue;
            }
            if (entry && typeof entry === "object") {
                const record = entry as Record<string, unknown>;
                const id = record.hashed_name ?? record.hash ?? record.name ?? record.experiment_name;
                if (matchesVideoGuardId(id)) {
                    node.splice(i, 1);
                    changed = true;
                    continue;
                }
                if (stripVideoGuardFromApex(record, depth + 1)) {
                    changed = true;
                }
            }
        }
        return changed;
    }

    const record = node as Record<string, unknown>;
    for (const key of [VIDEO_GUARD_EXPERIMENT, VIDEO_GUARD_HASH_STR, VIDEO_GUARD_HASH_INT_STR]) {
        if (Object.prototype.hasOwnProperty.call(record, key)) {
            delete record[key];
            changed = true;
        }
    }

    for (const value of Object.values(record)) {
        if (value && typeof value === "object" && stripVideoGuardFromApex(value, depth + 1)) {
            changed = true;
        }
    }

    return changed;
}

/**
 * Strips `2026-08-video-guard` from Apex experiment payloads (where absence
 * falls back to the disabled default config) and disables it (-1) in legacy
 * `experiments` arrays. Returns true if anything was modified.
 */
function disableVideoGuardInPayload(root: unknown): boolean {
    if (!root || typeof root !== "object") return false;
    const obj = root as Record<string, unknown>;
    let changed = false;

    if (obj.d && typeof obj.d === "object" && disableVideoGuardInPayload(obj.d)) {
        changed = true;
    }

    // 1. Legacy experiments array: [[hash, revision, bucket, ...], ...]
    if (Array.isArray(obj.experiments)) {
        for (const entry of obj.experiments) {
            if (
                Array.isArray(entry) &&
                (entry[0] === VIDEO_GUARD_HASH_UINT || entry[0] === VIDEO_GUARD_HASH_INT) &&
                entry[2] !== DISABLED_VARIANT
            ) {
                entry[2] = DISABLED_VARIANT;
                changed = true;
            }
        }
    }

    // 2. Apex experiments inside READY / STATE_UPDATE payloads
    if (obj.apex_experiments && typeof obj.apex_experiments === "object") {
        if (stripVideoGuardFromApex(obj.apex_experiments)) {
            changed = true;
        }
    }

    // 3. Direct Apex HTTP responses (e.g. GET /apex/experiments)
    for (const key of APEX_CONTAINER_KEYS) {
        if (obj[key] && typeof obj[key] === "object" && stripVideoGuardFromApex(obj[key])) {
            changed = true;
        }
    }

    return changed;
}

phoenix.hook(phoenix.gateway.ready, {
    before(payload) {
        if (payload?.user?.locale) {
            currentLocale = resolveLocale(payload.user.locale);
        }
        if (disableVideoGuardInPayload(payload)) {
            phoenix.log.info("Disabled 2026-08-video-guard in READY payload");
            return payload;
        }
        phoenix.log.debug("READY payload had no active 2026-08-video-guard entry");
    },
});

if (phoenix.gateway.stateUpdate) {
    phoenix.hook(phoenix.gateway.stateUpdate, {
        before(payload) {
            if (disableVideoGuardInPayload(payload)) {
                phoenix.log.info("Disabled 2026-08-video-guard in STATE_UPDATE payload");
                return payload;
            }
        },
    });
}

const removeResponseHook = phoenix.discord.onResponse(
    { pathIncludes: "experiments" },
    (res) => {
        if (res.status < 200 || res.status >= 300) return;
        const data = res.json<Record<string, unknown>>();
        if (data && disableVideoGuardInPayload(data)) {
            phoenix.log.info(`Disabled 2026-08-video-guard in ${res.method} ${res.path}`);
            return { body: data };
        }
    }
);

// ---------------------------------------------------------------------------
// Native library lifecycle & configuration
// ---------------------------------------------------------------------------

function syncNativeConfig(): void {
    const subnets = settings.subnets;
    const portRange = settings.portRange;

    const { validCount, invalid } = inspectSubnets(subnets);
    if (invalid.length > 0) {
        phoenix.log.warn("Ignoring invalid IPv4 CIDR subnet(s):", invalid.join(", "));
    }

    if (validCount === 0) {
        reportConfigError("subnets", subnets, "invalidSubnets");
        phoenix.log.error("Invalid subnets setting:", subnets);
    } else {
        clearConfigError("subnets");
    }

    if (!isValidPortRange(portRange)) {
        reportConfigError("portRange", portRange, "invalidPortRange");
        phoenix.log.error("Invalid portRange setting:", portRange);
    } else {
        clearConfigError("portRange");
    }

    if (nativeLibId === null || !phoenix.native) return;

    // Always push current values so an invalid setting disables spoofing in the
    // native library instead of silently falling back to defaults or stale state.
    try {
        const reply = phoenix.native.call(
            nativeLibId,
            "vgb_configure",
            JSON.stringify({ subnets, portRange })
        );
        if (reply) {
            try {
                const parsed = JSON.parse(reply) as { ok?: boolean };
                if (parsed.ok === false) {
                    phoenix.log.warn("Native spoofing paused due to invalid config:", reply);
                    return;
                }
            } catch {
                // Non-JSON reply; fall through to debug log.
            }
        }
        phoenix.log.debug("vgb_configure reply:", reply);
    } catch (err) {
        phoenix.log.warn("vgb_configure call failed:", err);
    }
}

function resolveNativeArtifact(): NativeArtifact | null {
    const customUrl = settings.nativeUrl.trim();
    const customSha = settings.nativeSha256.trim().toLowerCase();
    if (customUrl || customSha) {
        if (customUrl.startsWith("https://") && SHA256_PATTERN.test(customSha)) {
            return { url: customUrl, sha256: customSha };
        }
        return null;
    }

    const key = `${phoenix.platform}-${settings.arch}`;
    const preset = NATIVE_BUILDS[key];
    if (
        preset &&
        preset.url.startsWith("https://") &&
        SHA256_PATTERN.test(preset.sha256)
    ) {
        return { url: preset.url, sha256: preset.sha256.toLowerCase() };
    }
    return null;
}

/**
 * Queues a load of the currently configured native library. Loads run one at a
 * time: Sunbird keeps a library live (and hooked) once loaded, so each load must
 * know the previous one's id to unhook it before installing its own detour.
 */
function loadNative({ silentIfIncomplete = false } = {}): Promise<void> {
    const seq = ++loadSeq;
    loadQueue = loadQueue.then(() => runLoad(seq, silentIfIncomplete));
    return loadQueue;
}

async function runLoad(seq: number, silentIfIncomplete: boolean): Promise<void> {
    // Skip if a newer request is already queued; it will read the latest settings.
    if (unloaded || seq !== loadSeq) return;

    if (!phoenix.native) {
        if (!silentIfIncomplete) {
            phoenix.log.warn(
                "phoenix.native is not available yet. Accept the native-code permission prompt in Sunbird Settings to enable SelectProtocol spoofing."
            );
        }
        return;
    }

    const artifact = resolveNativeArtifact();
    if (!artifact) {
        if (!silentIfIncomplete) {
            phoenix.log.warn(
                `No valid native library HTTPS URL + 64-char SHA-256 configured for ${phoenix.platform}-${settings.arch}. Set them in plugin settings.`
            );
        }
        return;
    }

    const artifactKey = `${artifact.url}#${artifact.sha256}`;
    if (nativeLibId !== null && loadedArtifactKey === artifactKey) {
        return;
    }

    // If switching to a different native library mid-session, unhook the previous
    // one first so ShadowHook allows the new library to install its detour.
    if (nativeLibId !== null) {
        try {
            const reply = phoenix.native.call(nativeLibId, "vgb_unhook");
            phoenix.log.debug("vgb_unhook reply:", reply);
        } catch (err) {
            phoenix.log.warn("Failed to unhook previous native library:", err);
        }
        nativeLibId = null;
        loadedArtifactKey = null;
    }

    try {
        const id = await phoenix.native.load(artifact.url, artifact.sha256);
        if (unloaded) return;

        // Record the id even if a newer request is queued, so that it can unhook this library.
        nativeLibId = id;
        loadedArtifactKey = artifactKey;
        phoenix.log.info("Loaded native library, id =", nativeLibId);
        syncNativeConfig();
    } catch (err) {
        if (unloaded) return;
        phoenix.log.error("Failed to load native library:", err);
    }
}

async function init(): Promise<void> {
    try {
        const me = await phoenix.discord.me();
        if (!unloaded && me?.locale) {
            currentLocale = resolveLocale(me.locale);
        }
    } catch {
        // Cache may not be populated yet; READY hook will also update locale.
    }

    await loadNative();
}

phoenix.onUnload(() => {
    unloaded = true;
    loadSeq++;
    removeResponseHook();
    nativeLibId = null;
    loadedArtifactKey = null;
    lastReportedValue.clear();
});

phoenix.log.info("Started");
void init();
