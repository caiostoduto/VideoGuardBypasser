#!/usr/bin/env node
// Runs automated error-handling tests against the bundled install.sh so you can
// preview every error screen without touching ~/Vencord (runs natively on Node 24+).
//
// Usage:
//   node scripts/test-installer.ts [--lang en|pt] [--tag v1.0.0]

import { spawnSync } from "node:child_process";
import {
    chmodSync,
    existsSync,
    mkdirSync,
    mkdtempSync,
    readdirSync,
    readFileSync,
    rmSync,
    symlinkSync,
    writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { ROOT } from "./build-release.ts";

interface ScenarioResult {
    name: string;
    passed: boolean;
    exitCode: number | null;
}

function parseArgs(argv: readonly string[]): { lang: string; tag: string } {
    let lang = "en";
    let tag = "v1.0.0";
    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i];
        if (arg === "--lang" && argv[i + 1]) lang = argv[++i];
        else if (arg.startsWith("--lang=")) lang = arg.slice(7);
        else if (arg === "--tag" && argv[i + 1]) tag = argv[++i];
        else if (arg.startsWith("--tag=")) tag = arg.slice(6);
        else throw new Error(`Unknown argument: ${arg}`);
    }
    return { lang, tag };
}

function which(cmd: string): string | null {
    const res = spawnSync("sh", ["-c", `command -v ${cmd}`], { encoding: "utf8" });
    const out = String(res.stdout ?? "").trim();
    return res.status === 0 && out ? out : null;
}

function makeMinimalBinDir(dir: string, include: readonly string[]): string {
    mkdirSync(dir, { recursive: true });
    for (const cmd of include) {
        const found = which(cmd);
        if (found) {
            const dest = join(dir, cmd);
            if (!existsSync(dest)) symlinkSync(found, dest);
        }
    }
    return dir;
}

function initLocalRepoWithRemote(
    baseDir: string,
    name: string,
    files: Record<string, string>,
): string {
    const remote = join(baseDir, `${name}-remote.git`);
    const work = join(baseDir, name);
    spawnSync("git", ["init", "--bare", remote], { stdio: "ignore" });
    spawnSync("git", ["clone", remote, work], { stdio: "ignore" });
    for (const [rel, content] of Object.entries(files)) {
        writeFileSync(join(work, rel), content, "utf8");
    }
    spawnSync("git", ["-C", work, "config", "user.email", "test@local"], { stdio: "ignore" });
    spawnSync("git", ["-C", work, "config", "user.name", "Test"], { stdio: "ignore" });
    spawnSync("git", ["-C", work, "add", "."], { stdio: "ignore" });
    spawnSync("git", ["-C", work, "commit", "-m", "init"], { stdio: "ignore" });
    spawnSync("git", ["-C", work, "push", "-u", "origin", "HEAD"], { stdio: "ignore" });
    return work;
}

/**
 * Runs a command detached from /dev/tty (via python3 os.setsid when available)
 * so interactive prompts never block waiting for keyboard input.
 */
function runDetached(
    scriptPath: string,
    args: readonly string[],
    env: Record<string, string | undefined>,
): { status: number | null; output: string } {
    const python = which("python3");
    const res = python
        ? spawnSync(
              python,
              [
                  "-c",
                  "import os, sys; os.setsid(); os.execv(sys.argv[1], sys.argv[1:])",
                  "/usr/bin/env",
                  "bash",
                  scriptPath,
                  ...args,
              ],
              { env, encoding: "utf8", timeout: 30_000 },
          )
        : spawnSync("bash", [scriptPath, ...args], {
              env,
              stdio: ["ignore", "pipe", "pipe"],
              encoding: "utf8",
              timeout: 30_000,
          });

    return {
        status: res.status,
        output: `${String(res.stdout ?? "")}${String(res.stderr ?? "")}`,
    };
}

/**
 * Runs install.sh inside a pseudo-TTY so we can feed keypresses (e.g. "1" for build target)
 * and see the real pnpm build failure screen.
 */
function runWithPtyInput(
    scriptPath: string,
    args: readonly string[],
    env: Record<string, string | undefined>,
    keys: string,
): { status: number | null; output: string } | null {
    const python = which("python3");
    if (!python) return null;

    const py = `
import os, pty, select, sys, time
keys = sys.argv[1].encode()
cmd = sys.argv[2:]
pid, fd = pty.fork()
if pid == 0:
    os.execvp(cmd[0], cmd)
buf = bytearray()
sent_update = False
sent_target = False
deadline = time.time() + 30
while time.time() < deadline:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        buf.extend(chunk)
        if not sent_update and (b"[Y/n]" in buf or b"[S/n]" in buf):
            os.write(fd, b"n")
            sent_update = True
        if not sent_target and (b"[1/2/3]" in buf):
            os.write(fd, keys)
            sent_target = True
    wpid, status = os.waitpid(pid, os.WNOHANG)
    if wpid == pid:
        while True:
            r2, _, _ = select.select([fd], [], [], 0.05)
            if not r2:
                break
            try:
                chunk = os.read(fd, 4096)
                if not chunk:
                    break
                buf.extend(chunk)
            except OSError:
                break
        sys.stdout.buffer.write(buf)
        sys.exit(os.waitstatus_to_exitcode(status))
_, status = os.waitpid(pid, 0)
sys.stdout.buffer.write(buf)
sys.exit(os.waitstatus_to_exitcode(status))
`;
    const res = spawnSync(python, ["-c", py, keys, "bash", scriptPath, ...args], {
        env,
        encoding: "utf8",
        timeout: 35_000,
    });
    return {
        status: res.status,
        output: `${String(res.stdout ?? "")}${String(res.stderr ?? "")}`,
    };
}

function main(): void {
    const { lang, tag } = parseArgs(process.argv.slice(2));
    const tmp = mkdtempSync(join(tmpdir(), "vgb-errtest-"));
    const results: ScenarioResult[] = [];

    try {
        // 1. Bundle valid + 404 + bad-sha256 installers
        const distOk = join(tmp, "dist-ok");
        const dist404 = join(tmp, "dist-404");
        const buildScript = join(ROOT, "scripts", "build-release.ts");

        for (const [t, out] of [
            [tag, distOk],
            ["v9.9.9-nonexistent-test", dist404],
        ] as const) {
            const b = spawnSync("node", [buildScript, "--tag", t, "--out", out], {
                encoding: "utf8",
            });
            if (b.status !== 0) {
                throw new Error(`build-release.ts failed: ${String(b.stderr ?? b.stdout)}`);
            }
        }

        const okSh = join(distOk, "install.sh");
        // Serve the plugin from the local bundle: the published asset for `tag` stops
        // matching the bundled SHA-256 as soon as vencord/index.ts changes.
        writeFileSync(
            okSh,
            readFileSync(okSh, "utf8").replace(
                /^PLUGIN_URL=.*/m,
                () => `PLUGIN_URL="${pathToFileURL(join(distOk, "vencord-index.ts")).href}"`,
            ),
            "utf8",
        );
        const sh404 = join(dist404, "install.sh");
        const badShaSh = join(distOk, "install-badsha.sh");
        writeFileSync(
            badShaSh,
            readFileSync(okSh, "utf8").replace(
                /^PLUGIN_SHA256=.*/m,
                'PLUGIN_SHA256="0000000000000000000000000000000000000000000000000000000000000000"',
            ),
            "utf8",
        );
        chmodSync(badShaSh, 0o755);

        const baseTools = [
            "bash", "sh", "awk", "sed", "tr", "wc", "mktemp", "rm", "clear",
            "printf", "grep", "head", "tail", "cat", "mkdir", "chmod", "uname", "env",
        ];

        const runCase = (
            name: string,
            run: () => { status: number | null; output: string } | null,
            expectPattern: RegExp,
            extraCheck: () => boolean = () => true,
        ): void => {
            console.log(`\n════════════════════════════════════════════════════════════`);
            console.log(`  TEST: ${name}`);
            console.log(`════════════════════════════════════════════════════════════`);
            const res = run();
            if (!res) {
                console.log("  (skipped: python3 not available)");
                return;
            }
            const clean = res.output.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "");
            // Strip terminal clear-screen/scrollback sequences so earlier test outputs stay visible.
            const printable = res.output.replace(/\x1b\[(?:H|2J|3J)/g, "");
            console.log(printable.trimEnd());
            const passed = res.status !== 0 && expectPattern.test(clean) && extraCheck();
            results.push({ name, passed, exitCode: res.status });
            console.log(
                passed
                    ? `\n  [PASS] exited ${res.status} with expected error`
                    : `\n  [FAIL] exited ${res.status}, pattern ${expectPattern} not matched or extra check failed`,
            );
        };

        const baseEnv: Record<string, string | undefined> = {
            ...process.env,
            TERM: "dumb",
            FORCE_COLOR: "1",
        };

        // Case 1: Missing git
        const noGitBin = makeMinimalBinDir(join(tmp, "bin-nogit"), baseTools);
        runCase(
            "1. Missing git",
            () => runDetached(okSh, ["--lang", lang], { ...baseEnv, PATH: noGitBin }),
            /git (is required|é necessário)/i,
        );

        // Case 2: Missing curl & wget
        const noDlBin = makeMinimalBinDir(join(tmp, "bin-nodl"), [...baseTools, "git"]);
        runCase(
            "2. Missing curl/wget",
            () => runDetached(okSh, ["--lang", lang], { ...baseEnv, PATH: noDlBin }),
            /(curl|wget)/i,
        );

        // Case 3: Directory exists, not a git repo
        const notGitDir = join(tmp, "not-a-git-repo");
        mkdirSync(notGitDir, { recursive: true });
        runCase(
            "3. Existing non-git directory",
            () => runDetached(okSh, ["--lang", lang, "--vencord-dir", notGitDir], baseEnv),
            /(not a Git repository|não é um repositório Git)/i,
        );

        // Case 4: git pull --ff-only failure
        const badPullDir = join(tmp, "bad-pull");
        spawnSync("git", ["init", badPullDir], { stdio: "ignore" });
        spawnSync("git", ["-C", badPullDir, "remote", "add", "origin", "https://127.0.0.1:1/nope.git"], {
            stdio: "ignore",
        });
        runCase(
            "4. git pull --ff-only failure",
            () => runDetached(okSh, ["--lang", lang, "--vencord-dir", badPullDir], baseEnv),
            /(fast-forward|pull --ff-only)/i,
        );

        // Case 5: Missing package.json inside valid git repo
        const noPkgDir = initLocalRepoWithRemote(tmp, "no-pkg", { "README.md": "empty\n" });
        runCase(
            "5. Missing package.json",
            () => runDetached(okSh, ["--lang", lang, "--vencord-dir", noPkgDir], baseEnv),
            /package\.json/i,
        );

        // Helper fake repo with minimal package.json + pnpm-lock.yaml so pnpm install succeeds fast
        const dummyPkg = JSON.stringify(
            {
                name: "vencord-test",
                engines: { node: ">=20" },
                scripts: {
                    build: "echo 'Error: simulated TypeScript/esbuild failure' >&2; exit 1",
                },
            },
            null,
            2,
        );
        const dummyLock = "lockfileVersion: '9.0'\n";

        // Case 6: Plugin download 404 (bad release tag)
        const dir404 = initLocalRepoWithRemote(tmp, "repo-404", {
            "package.json": dummyPkg,
            "pnpm-lock.yaml": dummyLock,
        });
        runCase(
            "6. Plugin download 404",
            () => runDetached(sh404, ["--lang", lang, "--vencord-dir", dir404], baseEnv),
            /(Failed to download or verify|Falha ao baixar ou verificar)/i,
        );

        // Case 7: Plugin SHA-256 mismatch
        const dirBadSha = initLocalRepoWithRemote(tmp, "repo-badsha", {
            "package.json": dummyPkg,
            "pnpm-lock.yaml": dummyLock,
        });
        runCase(
            "7. Plugin SHA-256 mismatch",
            () => runDetached(badShaSh, ["--lang", lang, "--vencord-dir", dirBadSha], baseEnv),
            /SHA-256 mismatch/i,
            // The rejected file must not be left where a later build would compile it.
            () => readdirSync(join(dirBadSha, "src", "userplugins", "videoGuardBypasser")).length === 0,
        );

        // Case 8: Non-interactive terminal at Build target prompt
        const dirNoTty = initLocalRepoWithRemote(tmp, "repo-notty", {
            "package.json": dummyPkg,
            "pnpm-lock.yaml": dummyLock,
        });
        runCase(
            "8. No interactive terminal for build target",
            () => runDetached(okSh, ["--lang", lang, "--vencord-dir", dirNoTty], baseEnv),
            /(No interactive terminal|Nenhum terminal interativo)/i,
        );

        // Case 9: pnpm build failure (compiler log box)
        const dirBadBuild = initLocalRepoWithRemote(tmp, "repo-badbuild", {
            "package.json": dummyPkg,
            "pnpm-lock.yaml": dummyLock,
        });
        runCase(
            "9. pnpm build failure (log box)",
            () => runWithPtyInput(okSh, ["--lang", lang, "--vencord-dir", dirBadBuild], baseEnv, "1"),
            /(Vencord build failed|Falha ao compilar o Vencord)/i,
        );

        // Case 10: Option without a value (used to loop forever)
        runCase(
            "10. Option without a value",
            () => runDetached(okSh, ["--lang", lang, "--vencord-dir"], baseEnv),
            /--vencord-dir (requires a value|requer um valor)/i,
        );

        // Case 11: Relative --vencord-dir must resolve against the starting directory
        runCase(
            "11. Relative --vencord-dir",
            () => {
                const cwd = process.cwd();
                process.chdir(tmp);
                try {
                    return runWithPtyInput(okSh, ["--lang", lang, "--vencord-dir", "repo-badbuild"], baseEnv, "2");
                } finally {
                    process.chdir(cwd);
                }
            },
            /\/repo-badbuild[\s\S]*(Vencord build failed|Falha ao compilar o Vencord)/i,
        );

        // Summary
        console.log(`\n════════════════════════════════════════════════════════════`);
        const failed = results.filter((r) => !r.passed);
        for (const r of results) {
            console.log(`  ${r.passed ? "✔" : "✖"} ${r.name} (exit ${r.exitCode})`);
        }
        console.log(`════════════════════════════════════════════════════════════`);
        console.log(`Passed ${results.length - failed.length}/${results.length} error scenarios.`);
        if (failed.length > 0) process.exit(1);
    } finally {
        rmSync(tmp, { recursive: true, force: true });
    }
}

main();
