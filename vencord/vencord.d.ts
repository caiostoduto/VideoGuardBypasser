// Minimal ambient Vencord API declarations for standalone editor / tsc checking.
// When built inside Vencord (CI / installer), only `index.ts` is copied and Vencord's own types apply.

declare module "@api/Notifications" {
    export interface NotificationData {
        title: string;
        body: string;
        color?: string;
        permanent?: boolean;
        noPersist?: boolean;
        dismissOnClick?: boolean;
        onClick?(): void;
        onClose?(): void;
    }

    export function showNotification(data: NotificationData): Promise<void>;
}

declare module "@api/Settings" {
    import type { OptionType } from "@utils/types";

    interface StringOption {
        type: OptionType.STRING;
        description: string;
        default: string;
        placeholder?: string;
    }

    type OptionDef = StringOption;
    type StoreOf<T extends Record<string, OptionDef>> = {
        [K in keyof T]: T[K]["default"];
    };

    export function definePluginSettings<T extends Record<string, OptionDef>>(def: T): {
        def: T;
        store: StoreOf<T>;
    };
}

declare module "@utils/Logger" {
    export class Logger {
        constructor(name: string, color?: string);
        debug(...args: unknown[]): void;
        info(...args: unknown[]): void;
        warn(...args: unknown[]): void;
        error(...args: unknown[]): void;
    }
}

declare module "@utils/types" {
    export const enum OptionType {
        STRING = 0,
    }

    export interface PatchReplacement {
        match: string | RegExp;
        replace: string;
    }

    export interface Patch {
        find: string;
        replacement: PatchReplacement | PatchReplacement[];
    }

    export interface PluginAuthor {
        name: string;
        id: bigint;
    }

    export interface PluginDef {
        name: string;
        description: string;
        authors: PluginAuthor[];
        enabledByDefault?: boolean;
        settings?: unknown;
        patches?: Patch[];
        start?(): void;
        stop?(): void;
        [key: string]: unknown;
    }

    export default function definePlugin<T extends PluginDef>(plugin: T): T;
}

declare module "@webpack/common" {
    export const LocaleStore: {
        readonly locale: string;
    };
}
