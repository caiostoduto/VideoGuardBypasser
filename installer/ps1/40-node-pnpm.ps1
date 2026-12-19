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
        Stop-Install (T "No Node.js LTS release meets the required version $($S.ReqNode)." "Nenhuma versão LTS do Node.js atende à versão necessária $($S.ReqNode).")
    }
    if (-not (Ask-YesNo "Download Node.js LTS $ver (~100 MB installed)?" "Baixar Node.js $ver (~100 MB instalado)?" $true)) {
        Stop-Cancelled (T 'Node.js download cancelled.' 'Download do Node.js cancelado.')
    }
    $platform = Get-NodePlatform
    if (-not $platform) { Stop-Install (T 'Unsupported platform for the Node.js LTS build.' 'Plataforma não compatível com a versão LTS do Node.js.') }
    $archive   = Join-Path $InstallerDir "node-v$ver-$platform.zip"
    $extracted = Join-Path $InstallerDir "node-v$ver-$platform"
    New-Item -ItemType Directory -Force -Path $InstallerDir | Out-Null

    if (-not (Invoke-Fetch "https://nodejs.org/dist/v$ver/node-v$ver-$platform.zip" $archive `
            "Downloading Node.js LTS $ver..." "Baixando Node.js LTS $ver..." -Clear)) { Stop-Install (T 'Download failed.' 'Falha no download.') }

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
    if (-not $ok) { Stop-Install (T 'Extraction failed.' 'Falha ao extrair.') }
    Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue
    Add-ToPath $extracted
}

# Reads the version OUTSIDE the project so pnpm doesn't react to packageManager
function Get-PnpmVersionOf([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return '' }
    $ErrorActionPreference = 'Continue'
    Push-Location $env:TEMP
    try { $v = (& $Path -v 2>$null | Select-Object -Last 1) } catch { $v = '' } finally { Pop-Location }
    return ([string]$v).Trim()
}

function Use-LocalPnpm {
    # Prefer our local copy when it satisfies the required version; otherwise use the one on PATH
    $S.PnpmCmd = Find-App 'pnpm'
    $localVer = Get-PnpmVersionOf $LocalPnpmCmd
    if ($localVer -and (-not $S.ReqPnpm -or (Compare-Version $localVer $S.ReqPnpm) -ge 0)) {
        $S.PnpmCmd = $LocalPnpmCmd
        Add-ToPath (Split-Path -Parent $LocalPnpmCmd)
    }
}

function Install-Pnpm {
    $ver  = if ($S.ReqPnpm) { $S.ReqPnpm } else { 'latest' }
    $spec = "pnpm@$ver"
    if (-not (Ask-YesNo "Download $spec with npm (about 10 MB installed)?" "Baixar $spec com npm (cerca de 10 MB instalado)?" $true)) {
        Stop-Cancelled (T 'pnpm download cancelled.' 'Download do pnpm cancelado.')
    }
    $npm = Find-App 'npm.cmd'
    if (-not $npm) { Stop-Install (T 'npm was not found.' 'npm não encontrado.') }
    New-Item -ItemType Directory -Force -Path $InstallerDir | Out-Null
    if (-not (Invoke-Spin -En "Installing $spec locally..." -Pt "Instalando $spec localmente..." -Clear `
            -File $npm -ArgList @('install', '--prefix', $PnpmHome, $spec) -WorkDir $InstallerDir)) {
        Stop-Install (T "Failed to install $spec." "Falha ao instalar $spec.")
    }
    # Always use the freshly installed local copy from here on
    $S.PnpmCmd = $LocalPnpmCmd
    Add-ToPath (Split-Path -Parent $LocalPnpmCmd)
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
