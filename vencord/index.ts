/*
 * Vencord, a Discord client mod
 * Copyright (c) 2026 Caio Stoduto
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import { showNotification } from "@api/Notifications";
import { definePluginSettings } from "@api/Settings";
import { Logger } from "@utils/Logger";
import definePlugin, { OptionType } from "@utils/types";
import { LocaleStore } from "@webpack/common";

// ---------------------------------------------------------------------------
// Constants & types
// ---------------------------------------------------------------------------

const CIDR_PATTERN = /^(\d{1,3}(?:\.\d{1,3}){3})\/(\d{1,2})$/;
const PORT_RANGE_PATTERN = /^\s*(\d+)\s*-\s*(\d+)\s*$/;

const VALID_PORTS: PortRange = { min: 1024, max: 65535 };
const DEFAULT_SUBNETS = "190.98.192.0/18";
const DEFAULT_PORT_RANGE = "10000-20000";

interface PortRange { min: number; max: number; }
interface AddressRange { first: number; count: number; }

const DEFAULT_LOCALE = "en";

const TRANSLATIONS = {
    en: {
        invalidSubnets: `No valid IPv4 CIDR subnets configured. Check the Subnets setting (default: ${DEFAULT_SUBNETS}).`,
        invalidPortRange: `Invalid port range. Use min-max with both ports from 1024 to 65535 (default: ${DEFAULT_PORT_RANGE}).`
    },
    "pt-BR": {
        invalidSubnets: `Nenhuma sub-rede IPv4 CIDR válida configurada. Verifique a opção Subnets (padrão: ${DEFAULT_SUBNETS}).`,
        invalidPortRange: `Intervalo de portas inválido. Use mínimo-máximo com ambas entre 1024 e 65535 (padrão: ${DEFAULT_PORT_RANGE}).`
    }
} as const;

type Locale = keyof typeof TRANSLATIONS;
type TranslationKey = keyof typeof TRANSLATIONS[typeof DEFAULT_LOCALE];

const logger = new Logger("VideoGuardBypasser", "#f5afcb");

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

const settings = definePluginSettings({
    subnets: {
        description: `IPv4 subnets in CIDR notation, separated by spaces (default: ${DEFAULT_SUBNETS}).`,
        type: OptionType.STRING,
        placeholder: DEFAULT_SUBNETS,
        default: DEFAULT_SUBNETS
    },
    portRange: {
        description: `Inclusive port range in min-max format, 1024-65535 (default: ${DEFAULT_PORT_RANGE}).`,
        type: OptionType.STRING,
        placeholder: DEFAULT_PORT_RANGE,
        default: DEFAULT_PORT_RANGE
    }
});

// ---------------------------------------------------------------------------
// Localization & config error reporting
// ---------------------------------------------------------------------------

function resolveLocale(raw?: string): Locale {
    if (!raw) return DEFAULT_LOCALE;
    const normalized = raw.replace("_", "-").toLowerCase();
    const locales = Object.keys(TRANSLATIONS) as Locale[];

    const exact = locales.find(locale => locale.toLowerCase() === normalized);
    if (exact) return exact;

    const language = normalized.split("-")[0];
    return locales.find(locale => locale.toLowerCase().split("-")[0] === language) ?? DEFAULT_LOCALE;
}

function t(key: TranslationKey): string {
    return TRANSLATIONS[resolveLocale(LocaleStore.locale)][key];
}

// Each distinct bad value triggers a notification only once.
const lastReportedValue = new Map<string, string>();

function reportConfigError(setting: string, value: string, key: TranslationKey): void {
    if (lastReportedValue.get(setting) === value) return;
    lastReportedValue.set(setting, value);

    showNotification({
        title: "VideoGuardBypasser",
        body: t(key),
        color: "var(--status-danger)",
        noPersist: true
    });
}

function clearConfigError(setting: string): void {
    lastReportedValue.delete(setting);
}

// ---------------------------------------------------------------------------
// IPv4 helpers
// ---------------------------------------------------------------------------

function randomInt(min: number, max: number): number {
    return min + Math.floor(Math.random() * (max - min + 1));
}

function ipv4ToNumber(octets: number[]): number {
    return octets.reduce((value, octet) => value * 256 + octet, 0);
}

function numberToIpv4(address: number): string {
    return [24, 16, 8, 0]
        .map(shift => Math.floor(address / 2 ** shift) % 256)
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
    if (octets.some(octet => octet > 255) || prefix > 32) return null;

    const blockSize = 2 ** (32 - prefix);
    const network = Math.floor(ipv4ToNumber(octets) / blockSize) * blockSize;
    const hasReservedAddresses = prefix <= 30;

    return hasReservedAddresses
        ? { first: network + 1, count: blockSize - 2 }
        : { first: network, count: blockSize };
}

/**
 * Picks a uniformly random IPv4 address across all the given subnets.
 * @param subnets IPv4 subnets in CIDR notation, separated by whitespace.
 * @returns The address, or undefined if no valid subnet was provided.
 */
function randomIpFromSubnets(subnets: string): string | undefined {
    const tokens = subnets.trim().split(/\s+/).filter(Boolean);
    const ranges: AddressRange[] = [];

    for (const token of tokens) {
        const range = parseCidr(token);
        if (range) {
            ranges.push(range);
        } else {
            logger.warn("Ignoring invalid IPv4 CIDR subnet:", token);
        }
    }

    const totalAddresses = ranges.reduce((sum, range) => sum + range.count, 0);
    if (!totalAddresses) return undefined;

    let offset = Math.floor(Math.random() * totalAddresses);
    for (const range of ranges) {
        if (offset < range.count) return numberToIpv4(range.first + offset);
        offset -= range.count;
    }
}

// ---------------------------------------------------------------------------
// Port helpers
// ---------------------------------------------------------------------------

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

// ---------------------------------------------------------------------------
// Plugin
// ---------------------------------------------------------------------------

export default definePlugin({
    name: "VideoGuardBypasser",
    description: "Educational PoC: disables the Video Guard screenshare gate and replaces the IPv4 address and port reported to the voice websocket.",
    authors: [{ name: "Caio Stoduto", id: 0n }],
    enabledByDefault: true,
    settings,

    patches: [
        // Force every variation of the 2026-08-video-guard experiment to keep videoEnabled: true
        // purely in memory (nothing persisted, automatically reverted when disabled/uninstalled).
        {
            find: 'name:"2026-08-video-guard"',
            replacement: {
                match: /videoEnabled:(?:!1|false)/g,
                replace: "videoEnabled:!0"
            }
        },
        {
            find: "Connect called with already existing websocket",
            replacement: [
                {
                    match: /selectProtocol\((\i),(\i),(\i),(\i)\)\{/,
                    replace: "selectProtocol($1,$2,$3,$4){$3=$self.onSelectProtocol(this,$1,$3);"
                }
            ]
        }
    ],

    start() {
        logger.info("Started");
    },

    stop() {
        lastReportedValue.clear();
    },

    /**
     * Rewrites the address/port the client reports to the voice websocket after connecting to the RTC/SFU.
     * The client-reported IPv4 is used by the websocket for application-layer location policy censoring.
     * @param _sock The socket
     * @param protocol The connection protocol
     * @param data The connection data
     * @returns The updated connection data
     */
    onSelectProtocol(_sock: unknown, protocol: string, data: Record<string, unknown>) {
        // Never log `data`: it holds the user's real public IP, and users paste these logs into bug reports.
        logger.debug("onSelectProtocol:", protocol);
        if (protocol !== "udp") return data;

        const address = randomIpFromSubnets(settings.store.subnets);
        if (!address) {
            reportConfigError("subnets", settings.store.subnets, "invalidSubnets");
            logger.error("Failed to select random IP from subnets", settings.store.subnets);
            return data;
        }
        clearConfigError("subnets");

        const portRange = parsePortRange(settings.store.portRange);
        if (!portRange) {
            reportConfigError("portRange", settings.store.portRange, "invalidPortRange");
            logger.error("Failed to resolve port range", settings.store.portRange);
            return data;
        }
        clearConfigError("portRange");

        const port = randomInt(portRange.min, portRange.max);
        const updated = { ...data, address, port };

        logger.debug("onSelectProtocol rewritten to:", `${address}:${port}`);
        return updated;
    }
});
