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
function Write-Cancelled([string]$Text) { Write-Line '!' Red $Text }

function Stop-Install([string]$Text) {
    Write-Fail $Text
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

function Write-Section([string]$Text, [string]$Suffix = '') {
    Write-Host ''
    Write-Host -NoNewline "▸ $Text" -ForegroundColor Magenta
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
    $title = T 'Automatic installer' 'Instalador automático'
    if ($ReleaseTag -and $ReleaseTag -ne '__RELEASE_TAG__') {
        $title = "$title ($ReleaseTag)"
    }
    Write-Host ''
    Write-Host '  ╭──────────────────────────────────────────────╮' -ForegroundColor Cyan
    Write-Host '  │                                              │' -ForegroundColor Cyan
    Write-Host '  │      Vencord  ×  VideoGuardBypasser          │' -ForegroundColor Cyan
    Write-Host ("  │      " + $title.PadRight(39) + " │") -ForegroundColor Cyan
    Write-Host '  │                                              │' -ForegroundColor Cyan
    Write-Host '  ╰──────────────────────────────────────────────╯' -ForegroundColor Cyan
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
    Write-Fail $msg
    Write-Host ''
    ($log -split "`r?`n" | Where-Object { $_ -ne '' } | Select-Object -Last 25) |
        ForEach-Object { Write-Host $_ -ForegroundColor DarkGray }
    Write-Host ''
    return $false
}
