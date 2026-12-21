# ── Process, fetch, checksum & Git helpers ────────────────────────────────────
function Find-App([string]$Name) {
    $c = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    return $null
}

function Add-ToPath([string]$Dir) { $env:PATH = "$Dir;$env:PATH" }

function Invoke-Fetch([string]$Url, [string]$OutFile, [string]$En, [string]$Pt, [string]$DoneEn = '', [string]$DonePt = '', [switch]$Clear) {
    if ($S.Curl) { $exe = $S.Curl; $a = @('-fsSL', $Url, '-o', $OutFile) }
    else         { $exe = $S.Wget; $a = @('-qO', $OutFile, $Url) }
    $params = @{ En = $En; Pt = $Pt; File = $exe; ArgList = $a; DoneEn = $DoneEn; DonePt = $DonePt }
    if ($Clear) { $params.Clear = $true }
    return (Invoke-Spin @params)
}

function Test-FileSha256([string]$Path, [string]$Expected) {
    if (-not $Expected -or $Expected.StartsWith('__')) { return $true }
    try {
        $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $Expected.ToLowerInvariant()) {
            Write-Host "    │ expected: $($Expected.ToLowerInvariant())" -ForegroundColor DarkGray
            Write-Host "    │ got:      $actual" -ForegroundColor DarkGray
            return $false
        }
        return $true
    } catch {
        return $false
    }
}

# Git may be installed but missing from this session's PATH (e.g. just installed)
function Find-GitInKnownDirs {
    foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs'))) {
        if (-not $base) { continue }
        $exe = Join-Path $base 'Git\cmd\git.exe'
        if (Test-Path -LiteralPath $exe) { return $exe }
    }
    return $null
}

# Picks up PATH entries added by installers after this session started
function Update-PathFromRegistry {
    $current = $env:PATH -split ';'
    $fresh = @([Environment]::GetEnvironmentVariable('Path', 'Machine'),
               [Environment]::GetEnvironmentVariable('Path', 'User')) |
        Where-Object { $_ } | ForEach-Object { $_ -split ';' } | Where-Object { $_ }
    foreach ($p in $fresh) { if ($current -notcontains $p) { $env:PATH += ";$p" } }
}

function Install-Git {
    $winget = Find-App 'winget.exe'
    if (-not $winget) {
        Stop-Install `
            (T 'Git is required, and winget is not available to install it automatically.' `
               'Git é necessário, mas o winget não está disponível para instalá-lo automaticamente.') `
            (T 'Download Git from https://git-scm.com/install/windows, install it, then run this installer again.' `
               'Baixe o Git em https://git-scm.com/install/windows, instale-o e execute este instalador novamente.')
    }
    if (-not (Ask-YesNo 'Install Git for Windows with winget (~350 MB installed)?' `
                        'Instalar o Git for Windows com winget (~350 MB instalado)?' $true)) {
        Stop-Cancelled (T 'Git installation cancelled.' 'Instalação do Git cancelada.')
    }
    $ok = Invoke-Spin -En 'Installing Git for Windows...' -Pt 'Instalando o Git for Windows...' -Clear `
        -File $winget -ArgList @('install', '--id', 'Git.Git', '--exact', '--source', 'winget', '--silent',
                                 '--accept-package-agreements', '--accept-source-agreements')
    if (-not $ok) {
        Stop-Install `
            (T 'Failed to install Git for Windows via winget.' 'Falha ao instalar o Git for Windows via winget.') `
            (T 'Install Git manually from https://git-scm.com/install/windows and run this installer again.' `
               'Instale o Git manualmente em https://git-scm.com/install/windows e execute este instalador novamente.')
    }

    Update-PathFromRegistry
    $git = Find-App 'git.exe'
    if (-not $git) { $git = Find-GitInKnownDirs }
    if (-not $git) {
        Stop-Install `
            (T 'Git finished installing, but git.exe could not be found in PATH.' `
               'A instalação do Git terminou, mas git.exe não foi encontrado no PATH.') `
            (T 'Open a new PowerShell window and run this installer again.' `
               'Abra uma nova janela do PowerShell e execute este instalador novamente.')
    }
    Add-ToPath (Split-Path -Parent $git)
    return $git
}
