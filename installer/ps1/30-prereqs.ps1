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
    if (-not $Expected -or $Expected -eq '__PLUGIN_SHA256__') { return $true }
    try {
        $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
        return $actual -eq $Expected.ToLowerInvariant()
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
        Stop-Install (T 'git is required, and winget is not available to install it. Install git and run this script again.' `
                        'git é necessário, mas o winget não está disponível para instalá-lo. Instale o git e execute este script novamente.')
    }
    if (-not (Ask-YesNo 'Install Git for Windows with winget (~350 MB installed)?' `
                        'Instalar o Git for Windows com winget (~350 MB instalado)?' $true)) {
        Stop-Cancelled (T 'Git installation cancelled.' 'Instalação do Git cancelada.')
    }
    $ok = Invoke-Spin -En 'Installing Git for Windows...' -Pt 'Instalando o Git for Windows...' -Clear `
        -File $winget -ArgList @('install', '--id', 'Git.Git', '--exact', '--source', 'winget', '--silent',
                                 '--accept-package-agreements', '--accept-source-agreements')
    if (-not $ok) { Stop-Install (T 'Git installation failed.' 'Falha ao instalar o Git.') }

    Update-PathFromRegistry
    $git = Find-App 'git.exe'
    if (-not $git) { $git = Find-GitInKnownDirs }
    if (-not $git) {
        Stop-Install (T 'Git was installed but could not be found. Open a new terminal and run this script again.' `
                        'O Git foi instalado, mas não foi encontrado. Abra um novo terminal e execute este script novamente.')
    }
    Add-ToPath (Split-Path -Parent $git)
    return $git
}
