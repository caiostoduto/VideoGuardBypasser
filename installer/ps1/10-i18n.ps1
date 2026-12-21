# ── Language & state ──────────────────────────────────────────────────────────
if (-not $Language) {
    $Language = @($env:VG_LANG, $env:LC_ALL, $env:LC_MESSAGES, $env:LANG,
                  [Globalization.CultureInfo]::CurrentUICulture.Name) |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        Select-Object -First 1
}
if ($Language -like 'pt*') { $Language = 'pt' } else { $Language = 'en' }

function T([string]$En, [string]$Pt) { if ($Language -eq 'pt') { $Pt } else { $En } }

# Mutable state lives in one hashtable so nothing leaks into the caller's session
$S = @{
    Interactive = $false
    PnpmCmd     = $null
    ReqNode     = '22.0.0'
    ReqPnpm     = ''
    Finished    = $false
}
try { $S.Interactive = (-not [Console]::IsOutputRedirected) -and ([Console]::WindowWidth -gt 0) } catch {}

$InstallerDir = Join-Path $env:LOCALAPPDATA 'vencord-installer'
$PnpmHome     = Join-Path $InstallerDir 'pnpm'
$LocalPnpmExe = Join-Path $PnpmHome 'node_modules\pnpm\pnpm.exe'
$LocalPnpmCmd = Join-Path $PnpmHome 'node_modules\.bin\pnpm.cmd'
