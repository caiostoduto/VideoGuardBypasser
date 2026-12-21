// Minimal ambient Node.js 24+ declarations for zero-dependency scripts/*.ts.
// Keeps IDE and `tsc --noEmit` checks working without npm/node_modules.

interface ImportMeta {
    readonly url: string;
}

declare class Buffer extends Uint8Array {
    static from(input: string, encoding?: string): Buffer;
    toString(encoding?: string): string;
}

declare const process: {
    readonly argv: string[];
    readonly arch: string;
    readonly platform: string;
    readonly env: Record<string, string | undefined>;
    exit(code?: number): never;
};

declare const console: {
    log(...args: unknown[]): void;
    warn(...args: unknown[]): void;
    error(...args: unknown[]): void;
};

declare module "node:child_process" {
    export interface SpawnSyncOptions {
        cwd?: string;
        env?: Record<string, string | undefined>;
        stdio?: "inherit" | "pipe" | "ignore" | readonly ("inherit" | "pipe" | "ignore")[];
        encoding?: "utf8" | "utf-8";
        timeout?: number;
    }
    export interface SpawnSyncReturns<T = string | Buffer> {
        status: number | null;
        signal: string | null;
        stdout: T;
        stderr: T;
        error?: Error;
    }
    export function spawnSync(
        command: string,
        args?: readonly string[],
        options?: SpawnSyncOptions,
    ): SpawnSyncReturns;
}

declare module "node:crypto" {
    export interface Hash {
        update(data: string | Uint8Array): Hash;
        digest(encoding: "hex" | "base64"): string;
    }
    export function createHash(algorithm: string): Hash;
}

declare module "node:fs" {
    export function chmodSync(path: string, mode: number | string): void;
    export function copyFileSync(src: string, dest: string): void;
    export function existsSync(path: string): boolean;
    export function mkdirSync(path: string, options?: { recursive?: boolean }): string | undefined;
    export function mkdtempSync(prefix: string): string;
    export function readdirSync(path: string): string[];
    export function readFileSync(path: string): Buffer;
    export function readFileSync(path: string, encoding: "utf8" | "utf-8"): string;
    export function rmSync(path: string, options?: { recursive?: boolean; force?: boolean }): void;
    export function symlinkSync(target: string, path: string): void;
    export function writeFileSync(path: string, data: string | Uint8Array, encoding?: "utf8" | "utf-8"): void;
}

declare module "node:module" {
    export interface StripTypeScriptTypesOptions {
        mode?: "strip" | "transform";
        sourceMap?: boolean;
        sourceUrl?: string;
    }
    export function stripTypeScriptTypes(
        code: string,
        options?: StripTypeScriptTypesOptions,
    ): string;
}

declare module "node:os" {
    export function homedir(): string;
    export function tmpdir(): string;
}

declare module "node:path" {
    export function dirname(path: string): string;
    export function join(...paths: string[]): string;
    export function resolve(...paths: string[]): string;
}

declare module "node:url" {
    export function fileURLToPath(url: string): string;
}
