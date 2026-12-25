// @description Educational PoC: disables the Video Guard screenshare gate and replaces the IPv4 address and port reported to the voice server.
// @version 2.0.0
// @author Caio Stoduto
// @platform desktop
// @permissions gateway gateway-send discord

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
const VOICE_OP_SELECT_PROTOCOL = 1;

const CIDR_PATTERN = /^(\d{1,3}(?:\.\d{1,3}){3})\/(\d{1,2})$/;
const PORT_RANGE_PATTERN = /^\s*(\d+)\s*-\s*(\d+)\s*$/;

const VALID_PORTS: PortRange = { min: 1024, max: 65535 };
const DEFAULT_SUBNETS = "190.98.192.0/18";
const DEFAULT_PORT_RANGE = "10000-20000";

const DEFAULT_LOCALE = "en";

interface PortRange {
    min: number;
    max: number;
}

interface AddressRange {
    first: number;
    count: number;
}

interface ParsedSubnets {
    ranges: AddressRange[];
    totalAddresses: number;
    invalid: string[];
}

interface ValidatedConfig {
    ranges: AddressRange[];
    totalAddresses: number;
    portRange: PortRange;
}

const TRANSLATIONS = {
    en: {
        invalidSubnets: `No valid IPv4 CIDR subnets configured. Check the Subnets setting (default: ${DEFAULT_SUBNETS}).`,
        invalidPortRange: `Invalid port range. Use min-max with both ports from 1024 to 65535 (default: ${DEFAULT_PORT_RANGE}).`,
        unsupportedSunbird:
            "This Sunbird version lacks phoenix.voice.onSend (sunbird-tools/sunbird#1044). Update Sunbird to enable SelectProtocol spoofing.",
        statusActive: (rewrites: number) => `SelectProtocol hook active (${rewrites} rewrites)`,
        statusActivePaused: (rewrites: number) =>
            `SelectProtocol hook active (${rewrites} rewrites — paused: invalid config)`,
        statusUnsupported:
            "Unsupported Sunbird version (requires sunbird-tools/sunbird#1044 / phoenix.voice.onSend).",
    },
    "pt-BR": {
        invalidSubnets: `Nenhuma sub-rede IPv4 CIDR válida configurada. Verifique a opção Subnets (padrão: ${DEFAULT_SUBNETS}).`,
        invalidPortRange: `Intervalo de portas inválido. Use mínimo-máximo com ambas entre 1024 e 65535 (padrão: ${DEFAULT_PORT_RANGE}).`,
        unsupportedSunbird:
            "Esta versão do Sunbird não possui phoenix.voice.onSend (sunbird-tools/sunbird#1044). Atualize o Sunbird para ativar a reescrita de SelectProtocol.",
        statusActive: (rewrites: number) => `Hook de SelectProtocol ativo (${rewrites} reescritas)`,
        statusActivePaused: (rewrites: number) =>
            `Hook de SelectProtocol ativo (${rewrites} reescritas — pausado: configuração inválida)`,
        statusUnsupported:
            "Versão do Sunbird não suportada (requer sunbird-tools/sunbird#1044 / phoenix.voice.onSend).",
    },
} as const;

type Locale = keyof typeof TRANSLATIONS;
type TranslationTable = typeof TRANSLATIONS[typeof DEFAULT_LOCALE];
type TranslationKey = keyof TranslationTable;

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

let currentLocale: Locale = DEFAULT_LOCALE;
let voiceHookActive = false;
let rewriteCount = 0;
let removeVoiceSendHook: (() => void) | null = null;
let unloaded = false;
const lastReportedValue = new Map<string, string>();

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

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
            validateConfig();
        },
    },
    portRange: {
        type: "text",
        title: "Port range",
        description: `Inclusive port range in min-max format, 1024-65535 (default: ${DEFAULT_PORT_RANGE}).`,
        default: DEFAULT_PORT_RANGE,
        onChange() {
            validateConfig();
        },
    },
    checkStatus: {
        type: "button",
        title: "Check hook status",
        description: "Displays whether the SelectProtocol voice gateway hook is active and how many times it rewrote an endpoint.",
        onPress() {
            if (!voiceHookActive) {
                phoenix.ui.toast(t("statusUnsupported"));
                return;
            }
            const parsedSubnets = parseSubnets(settings.subnets);
            const portRange = parsePortRange(settings.portRange);
            const configValid = parsedSubnets.totalAddresses > 0 && portRange !== null;
            const msg = configValid
                ? t("statusActive", rewriteCount)
                : t("statusActivePaused", rewriteCount);
            phoenix.ui.toast(msg);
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
// IPv4 CIDR & port range helpers
// ---------------------------------------------------------------------------

function randomInt(min: number, max: number): number {
    return min + Math.floor(Math.random() * (max - min + 1));
}

function ipv4ToNumber(octets: number[]): number {
    return octets.reduce((value, octet) => value * 256 + octet, 0);
}

function numberToIpv4(address: number): string {
    return [24, 16, 8, 0]
        .map((shift) => Math.floor(address / 2 ** shift) % 256)
        .join(".");
}

/**
 * Parses a CIDR block into the range of usable host addresses.
 * Network and broadcast addresses are excluded, except for /31 and /32 blocks.
 */
function parseCidr(cidr: string): AddressRange | null {
    const match = cidr.match(CIDR_PATTERN);
    if (!match) return null;

    const octets = match[1].split(".").map(Number);
    const prefix = Number(match[2]);
    if (octets.some((octet) => octet > 255) || prefix > 32) return null;

    const blockSize = 2 ** (32 - prefix);
    const network = Math.floor(ipv4ToNumber(octets) / blockSize) * blockSize;
    const hasReservedAddresses = prefix <= 30;

    return hasReservedAddresses
        ? { first: network + 1, count: blockSize - 2 }
        : { first: network, count: blockSize };
}

function parseSubnets(input: string): ParsedSubnets {
    const tokens = input.trim().split(/\s+/).filter(Boolean);
    const ranges: AddressRange[] = [];
    const invalid: string[] = [];
    let totalAddresses = 0;

    for (const token of tokens) {
        const range = parseCidr(token);
        if (range) {
            ranges.push(range);
            totalAddresses += range.count;
        } else {
            invalid.push(token);
        }
    }

    return { ranges, totalAddresses, invalid };
}

function pickRandomIp(ranges: AddressRange[], totalAddresses: number): string {
    let offset = Math.floor(Math.random() * totalAddresses);
    for (const range of ranges) {
        if (offset < range.count) return numberToIpv4(range.first + offset);
        offset -= range.count;
    }
    const last = ranges[ranges.length - 1];
    return numberToIpv4(last.first + last.count - 1);
}

function isValidPort(port: number): boolean {
    return port >= VALID_PORTS.min && port <= VALID_PORTS.max;
}

/** Parses "min-max" into an ordered range, or null if malformed or out of bounds. */
function parsePortRange(input: string): PortRange | null {
    const match = input.match(PORT_RANGE_PATTERN);
    if (!match) return null;

    const first = Number(match[1]);
    const second = Number(match[2]);
    if (!isValidPort(first) || !isValidPort(second)) return null;

    return { min: Math.min(first, second), max: Math.max(first, second) };
}

function validateConfig(): ValidatedConfig | null {
    const subnets = settings.subnets;
    const portRangeInput = settings.portRange;

    const parsedSubnets = parseSubnets(subnets);
    if (parsedSubnets.invalid.length > 0) {
        phoenix.log.warn("Ignoring invalid IPv4 CIDR subnet(s):", parsedSubnets.invalid.join(", "));
    }

    let valid = true;
    if (parsedSubnets.totalAddresses === 0) {
        reportConfigError("subnets", subnets, "invalidSubnets");
        phoenix.log.error("Invalid subnets setting:", subnets);
        valid = false;
    } else {
        clearConfigError("subnets");
    }

    const portRange = parsePortRange(portRangeInput);
    if (!portRange) {
        reportConfigError("portRange", portRangeInput, "invalidPortRange");
        phoenix.log.error("Invalid portRange setting:", portRangeInput);
        valid = false;
    } else {
        clearConfigError("portRange");
    }

    if (!valid || !portRange) return null;
    return {
        ranges: parsedSubnets.ranges,
        totalAddresses: parsedSubnets.totalAddresses,
        portRange,
    };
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
// Voice gateway SELECT_PROTOCOL interception (server-side)
// ---------------------------------------------------------------------------

if (typeof phoenix.voice?.onSend === "function") {
    removeVoiceSendHook = phoenix.voice.onSend(VOICE_OP_SELECT_PROTOCOL, (payload) => {
        // Never log `payload`: it holds the user's real public IP, and users paste these logs into bug reports.
        if (!payload || payload.protocol !== "udp" || !payload.data || typeof payload.data !== "object") {
            return;
        }

        const config = validateConfig();
        if (!config) return;

        const address = pickRandomIp(config.ranges, config.totalAddresses);
        const port = randomInt(config.portRange.min, config.portRange.max);
        rewriteCount++;
        phoenix.log.info(`SelectProtocol UDP rewritten to ${address}:${port}`);

        return {
            ...payload,
            data: {
                ...payload.data,
                address,
                port,
            },
        };
    });
    voiceHookActive = true;
} else {
    phoenix.log.error(
        "phoenix.voice.onSend is unavailable (requires sunbird-tools/sunbird#1044). Update Sunbird to enable SelectProtocol spoofing."
    );
}

// ---------------------------------------------------------------------------
// Lifecycle
// ---------------------------------------------------------------------------

async function init(): Promise<void> {
    try {
        const me = await phoenix.discord.me();
        if (!unloaded && me?.locale) {
            currentLocale = resolveLocale(me.locale);
        }
    } catch {
        // Cache may not be populated yet; READY hook will also update locale.
    }

    if (unloaded) return;

    if (!voiceHookActive) {
        phoenix.ui.toast(t("unsupportedSunbird"));
        return;
    }

    validateConfig();
}

phoenix.onUnload(() => {
    unloaded = true;
    if (removeVoiceSendHook) {
        removeVoiceSendHook();
        removeVoiceSendHook = null;
    }
    removeResponseHook();
    lastReportedValue.clear();
});

phoenix.log.info("Started");
void init();
