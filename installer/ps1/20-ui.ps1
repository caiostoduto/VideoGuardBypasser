# ── Output & interaction helpers ──────────────────────────────────────────────
function Write-Line([string]$Symbol, [ConsoleColor]$Color, [string]$Text, [string]$Note = '') {
    Write-Host -NoNewline '  '
    Write-Host -NoNewline $Symbol -ForegroundColor $Color
    Write-Host -NoNewline " $Text"
    if ($Note) { Write-Host -NoNewline " ($Note)" -ForegroundColor DarkGray }
    Write-Host ''
}
function Write-Info([string]$Text) { Write-Line '●' Blue $Text }
function Write-Ok([string]$Text, [string]$Note = '') { Write-Line '✔' Green $Text $Note }
function Write-Warn([string]$Text, [string]$Note = '') { Write-Line '!' Yellow $Text $Note }
function Write-Fail([string]$Text) { Write-Line '✖' Red $Text }
function Write-Hint([string]$Text) {
    Write-Host -NoNewline '    → ' -ForegroundColor DarkGray
    $parts = [regex]::Split($Text, '(https://[^\s),]*[^\s).,)])')
    foreach ($part in $parts) {
        if ($part -match '^https://') {
            Write-Host -NoNewline $part -ForegroundColor Blue
        } elseif ($part) {
            Write-Host -NoNewline $part
        }
    }
    Write-Host ''
}
function Write-Cancelled([string]$Text) { Write-Line '!' Red $Text }

function Stop-Install([string]$Text, [string]$Hint = '') {
    Write-Fail $Text
    if ($Hint) { Write-Hint $Hint }
    Write-Host ("    " + (T 'Need help?' 'Precisa de ajuda?') + " $IssuesUrl") -ForegroundColor DarkGray
    Write-Host ''
    $S.Finished = $true
    $global:LASTEXITCODE = 1
    throw 'VG_ABORT'
}
function Stop-Cancelled([string]$Text) {
    Write-Cancelled $Text
    $S.Finished = $true
    $global:LASTEXITCODE = 1
    throw 'VG_ABORT'
}

function Write-Section([string]$Step, [string]$Text, [string]$Suffix = '') {
    Write-Host ''
    Write-Host -NoNewline "[$Step] " -ForegroundColor Magenta
    Write-Host -NoNewline $Text -ForegroundColor White
    if ($Suffix) { Write-Host -NoNewline "  $Suffix" -ForegroundColor DarkGray }
    Write-Host ''
}

function Clear-Line {
    if (-not $S.Interactive) { return }
    try {
        $w = [Console]::WindowWidth
        Write-Host -NoNewline ("`r" + (' ' * [Math]::Max(1, $w - 1)) + "`r")
    } catch { Write-Host -NoNewline "`r" }
}

function Show-Banner {
    $hasTag   = $ReleaseTag -and -not $ReleaseTag.StartsWith('__')
    $subtitle = (T 'Automatic installer' 'Instalador automático') + '  ·  ' + (T 'by' 'por') + " $Author"

    Write-Host ''
    Write-Host '         ✦' -ForegroundColor Cyan

    Write-Host -NoNewline '       ·   ·   ' -ForegroundColor DarkGray
    Write-Host -NoNewline '✧' -ForegroundColor Magenta
    Write-Host -NoNewline '    '
    Write-Host -NoNewline 'Vencord  ×  VideoGuardBypasser' -ForegroundColor Cyan
    if ($hasTag) { Write-Host -NoNewline "  ($ReleaseTag)" -ForegroundColor DarkGray }
    Write-Host ''

    Write-Host -NoNewline '      '
    Write-Host -NoNewline '✦' -ForegroundColor Magenta
    Write-Host -NoNewline '  ·  ' -ForegroundColor DarkGray
    Write-Host -NoNewline '✦' -ForegroundColor Cyan
    Write-Host "       $subtitle" -ForegroundColor DarkGray

    Write-Host -NoNewline '         ·   ·      ' -ForegroundColor DarkGray
    Write-Host $RepoUrl -ForegroundColor Blue

    Write-Host -NoNewline '       '
    Write-Host -NoNewline '✧' -ForegroundColor Yellow
    Write-Host '   ˚' -ForegroundColor DarkGray
    Write-Host ''
}

function Show-Help {
    Show-Banner
    Write-Host (T 'Usage:' 'Uso:') -ForegroundColor White
    Write-Host '  .\install.ps1 [-Language en|pt] [-VencordDir PATH] [-Help | --help]'
    Write-Host ''
    Write-Host (T 'Options:' 'Opções:') -ForegroundColor White
    Write-Host -NoNewline '  -Language en|pt        ' -ForegroundColor Cyan
    Write-Host (T 'Force installer language (auto-detected by default)' 'Força o idioma do instalador (detectado automaticamente)')
    Write-Host -NoNewline '  -VencordDir PATH       ' -ForegroundColor Cyan
    Write-Host (T 'Directory where Vencord is cloned/updated (default: ~\Vencord)' 'Diretório onde o Vencord será clonado/atualizado (padrão: ~\Vencord)')
    Write-Host -NoNewline '  -Help, -h, --help      ' -ForegroundColor Cyan
    Write-Host (T 'Show this help message and exit' 'Exibe esta mensagem de ajuda e sai')
    Write-Host ''
    Write-Host (T 'Examples:' 'Exemplos:') -ForegroundColor White
    Write-Host "  irm $RepoUrl/releases/latest/download/install.ps1 | iex"
    Write-Host "  `$s = irm '$RepoUrl/releases/latest/download/install.ps1'; & ([scriptblock]::Create(`$s)) -Language pt -VencordDir `"`$HOME\Vencord`""
    Write-Host ''
}

# Returns the pressed character, '' for Enter, or $null if no terminal is available
function Read-Key {
    try {
        while ($true) {
            $k = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
            if ($k.VirtualKeyCode -eq 13) { return '' }
            if ($k.Character -ne [char]0) { return [string]$k.Character }
        }
    } catch { return $null }
}

function Ask-YesNo([string]$En, [string]$Pt, [bool]$DefaultYes = $true) {
    if ($DefaultYes) { $hint = T 'Y/n' 'S/n' } else { $hint = T 'y/N' 's/N' }
    Write-Host -NoNewline '  '
    Write-Host -NoNewline '?' -ForegroundColor Yellow
    Write-Host -NoNewline " $(T $En $Pt) "
    Write-Host -NoNewline "[$hint]" -ForegroundColor DarkGray
    Write-Host -NoNewline ' '
    while ($true) {
        $k = Read-Key
        if ($null -eq $k) { Write-Host ''; return $DefaultYes }
        if ($k -eq '') { $ans = $DefaultYes }
        elseif ($k -match '^[YySs]$') { $ans = $true }
        elseif ($k -match '^[Nn]$') { $ans = $false }
        else { continue }
        if ($S.Interactive) { Clear-Line }
        elseif ($ans) { Write-Host (T 'yes' 'sim') }
        else { Write-Host (T 'no' 'não') }
        return $ans
    }
}

function ConvertTo-ArgString([string[]]$Items) {
    ($Items | ForEach-Object {
        if ($_ -eq '' -or $_ -match '[\s"]') {
            '"' + (($_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"'
        } else { $_ }
    }) -join ' '
}

# Runs a command hidden with a spinner on a single line (like spin_run in the bash script).
# Returns $true on success, $false on failure (after printing the tail of the log).
function Invoke-Spin {
    param(
        [string]$En, [string]$Pt,
        [string]$File, [string[]]$ArgList = @(),
        [string]$DoneEn = '', [string]$DonePt = '',
        [switch]$Clear,
        [string]$WorkDir = (Get-Location).ProviderPath
    )
    $msg  = T $En $Pt
    $done = if ($DoneEn) { T $DoneEn $DonePt } else { $msg }
    $frames = @('⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏')

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    if ($File -match '\.(cmd|bat)$') {
        $psi.FileName  = if ($env:ComSpec) { $env:ComSpec } else { 'cmd.exe' }
        $psi.Arguments = '/d /s /c "' + (ConvertTo-ArgString (@($File) + $ArgList)) + '"'
    } else {
        $psi.FileName  = $File
        $psi.Arguments = ConvertTo-ArgString $ArgList
    }
    $psi.WorkingDirectory       = $WorkDir
    $psi.UseShellExecute        = $false
    $psi.CreateNoWindow         = $true
    $psi.RedirectStandardInput  = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true

    $p = $null
    $log = ''
    $rc = 1
    try {
        if ($S.Interactive) { try { [Console]::CursorVisible = $false } catch {} }
        try {
            $p = [System.Diagnostics.Process]::Start($psi)
        } catch {
            $log = $_.Exception.Message
            $p = $null
        }
        if ($p) {
            $p.StandardInput.Close()
            $outTask = $p.StandardOutput.ReadToEndAsync()
            $errTask = $p.StandardError.ReadToEndAsync()
            $i = 0
            while (-not $p.HasExited) {
                if ($S.Interactive) {
                    Write-Host -NoNewline "`r  "
                    Write-Host -NoNewline $frames[$i % $frames.Count] -ForegroundColor Cyan
                    Write-Host -NoNewline " $msg"
                }
                $i++
                Start-Sleep -Milliseconds 100
            }
            $p.WaitForExit()
            $rc  = $p.ExitCode
            $log = $outTask.Result + $errTask.Result
        }
    } finally {
        if ($p -and -not $p.HasExited) { try { $p.Kill() } catch {} }
        if ($S.Interactive) { try { [Console]::CursorVisible = $true } catch {} }
    }

    if ($rc -eq 0) {
        Clear-Line
        if (-not $Clear) { Write-Ok $done }
        return $true
    }
    Clear-Line
    Write-Line '✖' Red $msg "exit $rc"
    $lines = @($log -split "`r?`n" | Where-Object { $_ -ne '' } | Select-Object -Last 30)
    if ($lines.Count -gt 0) {
        Write-Host ("    ┌─ " + (T 'Command output (last lines):' 'Saída do comando (últimas linhas):')) -ForegroundColor DarkGray
        foreach ($l in $lines) {
            Write-Host -NoNewline '    │ ' -ForegroundColor DarkGray
            Write-Host $l
        }
        Write-Host '    └─' -ForegroundColor DarkGray
    }
    return $false
}
