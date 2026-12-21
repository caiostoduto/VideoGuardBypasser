# ── Versions, Node.js & pnpm ──────────────────────────────────────────────────
# -1 (A<B), 0 (A=B), 1 (A>B); ignores pre-release suffixes
function Compare-Version([string]$A, [string]$B) {
    $l = @((($A -split '[-+]')[0]).Split('.'))
    $r = @((($B -split '[-+]')[0]).Split('.'))
    for ($i = 0; $i -lt 3; $i++) {
        $x = 0; $y = 0
        if ($i -lt $l.Count) { [void][int]::TryParse($l[$i], [ref]$x) }
        if ($i -lt $r.Count) { [void][int]::TryParse($r[$i], [ref]$y) }
        if ($x -lt $y) { return -1 }
        if ($x -gt $y) { return 1 }
    }
    return 0
}

function Get-NodePlatform {
    switch ($env:PROCESSOR_ARCHITECTURE) {
        'AMD64' { return 'win-x64' }
        'ARM64' { return 'win-arm64' }
        default { return $null }
    }
}

function Get-NodeVersion {
    $node = Find-App 'node'
    if (-not $node) { return '' }
    $ErrorActionPreference = 'Continue'
    $v = (& $node -v 2>$null | Select-Object -First 1)
    return ([string]$v).Trim() -replace '^v', ''
}

function Use-LocalNode {
    $platform = Get-NodePlatform
    if (-not $platform -or -not (Test-Path $InstallerDir)) { return }
    $bestHome = $null; $bestVersion = $null
    foreach ($dir in (Get-ChildItem -LiteralPath $InstallerDir -Directory -Filter "node-v*-$platform" -ErrorAction SilentlyContinue)) {
        if (-not (Test-Path (Join-Path $dir.FullName 'node.exe'))) { continue }
        $m = [regex]::Match($dir.Name, '^node-v(.+)-' + [regex]::Escape($platform) + '$')
        if (-not $m.Success) { continue }
        $v = $m.Groups[1].Value
        if ((Compare-Version $v $S.ReqNode) -ge 0 -and
            (-not $bestVersion -or (Compare-Version $v $bestVersion) -gt 0)) {
            $bestHome = $dir.FullName; $bestVersion = $v
        }
    }
    if ($bestHome) { Add-ToPath $bestHome }
}

function Get-LatestLtsNode([string]$Minimum) {
    try {
        $releases = Invoke-RestMethod -Uri 'https://nodejs.org/dist/index.json'
        foreach ($r in $releases) {
            if (-not $r.lts) { continue }
            $v = ([string]$r.version).TrimStart('v')
            if ((Compare-Version $v $Minimum) -ge 0) { return $v }
        }
    } catch {}
    return $null
}

function Install-Node {
    $ver = Get-LatestLtsNode $S.ReqNode
    if (-not $ver) {
        Stop-Install `
            (T "Could not find a Node.js LTS release matching version $($S.ReqNode)+." `
               "Não foi possível encontrar uma versão LTS do Node.js compatível com $($S.ReqNode)+.") `
            (T "Check your internet connection to nodejs.org, or install Node.js $($S.ReqNode)+ manually and retry." `
               "Verifique sua conexão com nodejs.org ou instale o Node.js $($S.ReqNode)+ manualmente e tente novamente.")
    }
    if (-not (Ask-YesNo "Download Node.js LTS $ver (~100 MB installed)?" "Baixar Node.js LTS $ver (~100 MB instalado)?" $true)) {
        Stop-Cancelled (T 'Node.js download cancelled.' 'Download do Node.js cancelado.')
    }
    $platform = Get-NodePlatform
    if (-not $platform) {
        Stop-Install `
            (T "Unsupported CPU architecture ($env:PROCESSOR_ARCHITECTURE) for automatic Node.js download." `
               "Arquitetura de CPU ($env:PROCESSOR_ARCHITECTURE) sem suporte para download automático do Node.js.") `
            (T "Install Node.js $($S.ReqNode)+ manually from https://nodejs.org and run this installer again." `
               "Instale o Node.js $($S.ReqNode)+ manualmente em https://nodejs.org e execute este instalador novamente.")
    }
    $archive   = Join-Path $InstallerDir "node-v$ver-$platform.zip"
    $extracted = Join-Path $InstallerDir "node-v$ver-$platform"
    New-Item -ItemType Directory -Force -Path $InstallerDir | Out-Null

    if (-not (Invoke-Fetch "https://nodejs.org/dist/v$ver/node-v$ver-$platform.zip" $archive `
            "Downloading Node.js LTS $ver..." "Baixando Node.js LTS $ver..." -Clear)) {
        Stop-Install `
            (T "Failed to download Node.js LTS $ver from nodejs.org." `
               "Falha ao baixar o Node.js LTS $ver de nodejs.org.") `
            (T "Check your internet connection or install Node.js $($S.ReqNode)+ manually from https://nodejs.org." `
               "Verifique sua conexão com a internet ou instale o Node.js $($S.ReqNode)+ manualmente em https://nodejs.org.")
    }

    $tar = Find-App 'tar.exe'
    if ($tar) {
        $ok = Invoke-Spin -En 'Extracting Node.js...' -Pt 'Extraindo Node.js...' -Clear `
            -File $tar -ArgList @('-xf', $archive, '-C', $InstallerDir)
    } else {
        $ps = Find-App 'powershell.exe'
        $cmd = "Expand-Archive -LiteralPath '$($archive -replace "'", "''")' -DestinationPath '$($InstallerDir -replace "'", "''")' -Force"
        $ok = Invoke-Spin -En 'Extracting Node.js...' -Pt 'Extraindo Node.js...' -Clear `
            -File $ps -ArgList @('-NoProfile', '-NonInteractive', '-Command', $cmd)
    }
    if (-not $ok) {
        Stop-Install `
            (T "Failed to extract the Node.js archive ($archive)." `
               "Falha ao extrair o arquivo do Node.js ($archive).") `
            (T "Make sure you have enough free disk space and write permissions in $InstallerDir." `
               "Verifique se há espaço livre em disco e permissão de escrita em $InstallerDir.")
    }
    Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue
    Add-ToPath $extracted
}

# Reads the version OUTSIDE the project so pnpm doesn't react to packageManager.
# Uses ProcessStartInfo so .cmd and .exe work reliably regardless of spaces or PS execution policy.
function Get-PnpmVersionOf([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return '' }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    if ($Path -match '\.(cmd|bat)$') {
        $psi.FileName  = if ($env:ComSpec) { $env:ComSpec } else { 'cmd.exe' }
        $psi.Arguments = '/d /s /c "' + (ConvertTo-ArgString @($Path, '-v')) + '"'
    } else {
        $psi.FileName  = $Path
        $psi.Arguments = '-v'
    }
    $psi.WorkingDirectory       = if ($env:TEMP) { $env:TEMP } else { $HOME }
    $psi.UseShellExecute        = $false
    $psi.CreateNoWindow         = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true
    # Prevent pnpm's self-management from delegating `-v` to a different version via an ancestor package.json.
    $psi.EnvironmentVariables['npm_config_manage_package_manager_versions'] = 'false'
    $p = $null
    try {
        $p = [System.Diagnostics.Process]::Start($psi)
        if (-not $p) { return '' }
        $out = $p.StandardOutput.ReadToEnd()
        [void]$p.WaitForExit(10000)
        $lines = @($out -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^\d+\.\d+\.\d+' })
        if ($lines.Count -gt 0) { return ($lines | Select-Object -Last 1) }
        return ''
    } catch {
        return ''
    } finally {
        if ($p -and -not $p.HasExited) { try { $p.Kill() } catch {} }
    }
}

# Collects all runnable Windows pnpm candidates (.exe or .cmd) — avoids extensionless Unix shims
function Get-PnpmCandidates {
    $seen = @{}
    $list = New-Object System.Collections.Generic.List[string]
    $add = {
        param([string]$p)
        if (-not $p -or -not (Test-Path -LiteralPath $p)) { return }
        $key = $p.ToLowerInvariant()
        if (-not $seen.ContainsKey($key)) {
            $seen[$key] = $true
            $list.Add($p)
        }
    }

    # 1. Local installer copies first (pnpm 12 native .exe, then npm .cmd shim)
    & $add $LocalPnpmExe
    & $add $LocalPnpmCmd

    # 2. All pnpm.exe / pnpm.cmd on PATH
    foreach ($name in @('pnpm.exe', 'pnpm.cmd')) {
        foreach ($cmd in (Get-Command $name -All -CommandType Application -ErrorAction SilentlyContinue)) {
            & $add $cmd.Source
        }
    }

    # 3. Common Windows pnpm install locations (even if not yet in this session's PATH)
    $knownDirs = @(
        $env:PNPM_HOME,
        (Join-Path $env:LOCALAPPDATA 'pnpm'),
        (Join-Path $env:APPDATA 'npm'),
        (Join-Path $HOME '.local\share\pnpm')
    ) | Where-Object { $_ }
    foreach ($dir in $knownDirs) {
        foreach ($name in @('pnpm.exe', 'pnpm.cmd')) {
            & $add (Join-Path $dir $name)
        }
    }

    return $list
}

function Use-LocalPnpm {
    $bestCmd = $null
    $bestVer = ''
    foreach ($candidate in (Get-PnpmCandidates)) {
        $v = Get-PnpmVersionOf $candidate
        if (-not $v) { continue }
        $meetsReq = (-not $S.ReqPnpm) -or ((Compare-Version $v $S.ReqPnpm) -ge 0)
        if ($meetsReq) {
            # Prefer the first matching candidate (local installer copy comes first)
            $S.PnpmCmd = $candidate
            Add-ToPath (Split-Path -Parent $candidate)
            return
        }
        if (-not $bestVer -or (Compare-Version $v $bestVer) -gt 0) {
            $bestCmd = $candidate
            $bestVer = $v
        }
    }
    $S.PnpmCmd = $bestCmd
    if ($bestCmd) { Add-ToPath (Split-Path -Parent $bestCmd) }
}

function Install-Pnpm {
    $ver  = if ($S.ReqPnpm) { $S.ReqPnpm } else { 'latest' }
    $spec = "pnpm@$ver"
    if (-not (Ask-YesNo "Download $spec with npm (about 10 MB installed)?" "Baixar $spec com npm (cerca de 10 MB instalado)?" $true)) {
        Stop-Cancelled (T 'pnpm download cancelled.' 'Download do pnpm cancelado.')
    }
    $npm = Find-App 'npm.cmd'
    if (-not $npm) {
        Stop-Install `
            (T 'npm.cmd was not found alongside Node.js.' 'npm.cmd não foi encontrado junto com o Node.js.') `
            (T 'Reinstall Node.js from https://nodejs.org and run this installer again.' `
               'Reinstale o Node.js em https://nodejs.org e execute este instalador novamente.')
    }
    # Clear any stale local pnpm installation so an older shim/binary cannot linger
    if (Test-Path -LiteralPath $PnpmHome) {
        Remove-Item -LiteralPath $PnpmHome -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Force -Path $PnpmHome | Out-Null
    if (-not (Invoke-Spin -En "Installing $spec locally..." -Pt "Instalando $spec localmente..." -Clear `
            -File $npm -ArgList @('install', '--prefix', $PnpmHome, '--no-save', $spec) -WorkDir $InstallerDir)) {
        Stop-Install `
            (T "Failed to install $spec via npm." "Falha ao instalar $spec via npm.") `
            (T 'Check your internet connection to registry.npmjs.org and try again.' `
               'Verifique sua conexão com registry.npmjs.org e tente novamente.')
    }
    # Prefer pnpm 12's native pnpm.exe if present; otherwise fall back to npm's pnpm.cmd shim
    $S.PnpmCmd = if (Test-Path -LiteralPath $LocalPnpmExe) { $LocalPnpmExe } else { $LocalPnpmCmd }
    Add-ToPath (Split-Path -Parent $S.PnpmCmd)
}

function Report-Pnpm([string]$ViaEn = '', [string]$ViaPt = '') {
    $v = Get-PnpmVersionOf $S.PnpmCmd
    $notes = @(); $newer = $false
    if ($ViaEn) { $notes += (T "installed via $ViaEn" "instalado via $ViaPt") }
    if ($S.ReqPnpm -and $v -and (Compare-Version $v $S.ReqPnpm) -gt 0) {
        $newer = $true
        $notes += (T "newer than $($S.ReqPnpm)" "mais recente que $($S.ReqPnpm)")
    }
    $note = $notes -join ', '
    if ($newer) { Write-Warn "pnpm $v" $note } else { Write-Ok "pnpm $v" $note }
}

function Invoke-Pnpm([string]$En, [string]$Pt, [string]$DoneEn, [string]$DonePt, [string[]]$ArgList) {
    return (Invoke-Spin -En $En -Pt $Pt -DoneEn $DoneEn -DonePt $DonePt -File $S.PnpmCmd -ArgList $ArgList)
}

function Show-DocsLink {
    Write-Host ''
    Write-Info (T 'To install your custom build, follow this guide:' 'Para instalar sua build personalizada, siga este guia:')
    Write-Host ''
    Write-Host "    $DocsUrl" -ForegroundColor Blue
    Write-Host ("    " + (T "Built files: $VencordDir\dist" "Arquivos gerados: $VencordDir\dist")) -ForegroundColor DarkGray
}
