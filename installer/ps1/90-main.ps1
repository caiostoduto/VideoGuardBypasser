# ══════════════════════════════════════════════════════════════════════════════
#  Main
# ══════════════════════════════════════════════════════════════════════════════
$originalPath = $env:PATH
Push-Location
try {
    if ($S.Interactive) { try { Clear-Host } catch {} }
    Show-Banner

    # 1 ── Git & curl/wget ─────────────────────────────────────────────────────
    Write-Section (T 'Checking requirements' 'Verificando requisitos')
    $gitNote = ''
    $git = Find-App 'git.exe'
    if (-not $git) {
        $known = Find-GitInKnownDirs
        if ($known) {
            $git = $known
            Add-ToPath (Split-Path -Parent $known)
        } else {
            $git = Install-Git
            $gitNote = T 'installed via winget' 'instalado via winget'
        }
    }
    $S.Curl = Find-App 'curl.exe'
    $S.Wget = if ($S.Curl) { $null } else { Find-App 'wget.exe' }
    if (-not $S.Curl -and -not $S.Wget) {
        Stop-Install (T 'Neither curl nor wget is installed. Install one and run this script again.' 'curl e wget não estão instalados. Instale um deles e execute este script novamente.')
    }
    $ErrorActionPreference = 'Continue'
    $gitVer = ((& $git --version 2>$null | Select-Object -First 1) -replace '^git version\s+', '').Trim()
    if ($S.Curl) { $dlName = 'curl'; $dlVer = ((& $S.Curl --version 2>$null | Select-Object -First 1) -split '\s+')[1] }
    else         { $dlName = 'wget'; $dlVer = ((& $S.Wget --version 2>$null | Select-Object -First 1) -split '\s+')[2] }
    $ErrorActionPreference = 'Stop'
    Write-Host -NoNewline '  '
    Write-Host -NoNewline '✔' -ForegroundColor Green
    Write-Host -NoNewline " git $gitVer"
    if ($gitNote) { Write-Host -NoNewline " ($gitNote)" -ForegroundColor DarkGray }
    Write-Host -NoNewline ' '
    Write-Host -NoNewline '·' -ForegroundColor DarkGray
    Write-Host " $dlName $dlVer"

    # 2 ── Vencord repository ──────────────────────────────────────────────────
    $vencordShow = $VencordDir
    $homePrefix = $HOME.TrimEnd('\') + '\'
    if ($VencordDir.StartsWith($homePrefix, [StringComparison]::OrdinalIgnoreCase)) {
        $vencordShow = '~\' + $VencordDir.Substring($homePrefix.Length)
    }
    Write-Section (T 'Vencord repository' 'Repositório do Vencord')
    if (Test-Path -LiteralPath (Join-Path $VencordDir '.git') -PathType Container) {
        if (Ask-YesNo "Vencord found at $vencordShow. Update it?" "Vencord encontrado em $vencordShow. Atualizar?" $true) {
            if (-not (Invoke-Spin -En 'Updating Vencord...' -Pt 'Atualizando o Vencord...' `
                    -DoneEn "Vencord updated ($vencordShow)" -DonePt "Vencord atualizado ($vencordShow)" `
                    -File $git -ArgList @('-C', $VencordDir, 'pull', '--ff-only'))) {
                Stop-Install (T 'Update failed. Resolve the issue above and try again.' 'Falha ao atualizar. Resolva o problema acima e tente novamente.')
            }
        } else {
            Write-Ok "Vencord at $vencordShow" (T 'not updated' 'não atualizado')
        }
    } elseif (Test-Path -LiteralPath $VencordDir) {
        Stop-Install (T "$vencordShow exists but is not a git repository." "$vencordShow existe, mas não é um repositório git.")
    } else {
        if (-not (Invoke-Spin -En 'Cloning Vencord...' -Pt 'Clonando o Vencord...' `
                -DoneEn "Vencord cloned to $vencordShow" -DonePt "Vencord clonado em $vencordShow" `
                -File $git -ArgList @('clone', $VencordRepo, $VencordDir))) {
            Stop-Install (T 'Clone failed.' 'Falha ao clonar.')
        }
    }
    try { Set-Location -LiteralPath $VencordDir }
    catch { Stop-Install (T "Cannot enter $vencordShow" "Não foi possível entrar em $vencordShow") }

    # 3 ── Node & pnpm (versions from package.json) ────────────────────────────
    if (-not (Test-Path 'package.json')) { Stop-Install (T 'package.json not found.' 'package.json não encontrado.') }
    $package = Get-Content 'package.json' -Raw | ConvertFrom-Json
    $m = [regex]::Match([string]$package.engines.node, '\d+')
    if ($m.Success) { $S.ReqNode = $m.Value }
    $m = [regex]::Match([string]$package.packageManager, 'pnpm@([^+]+)')
    if ($m.Success) { $S.ReqPnpm = $m.Groups[1].Value }

    $pnpmReqShown = if ($S.ReqPnpm) { $S.ReqPnpm } else { 'latest' }
    Write-Section (T 'Node.js & pnpm' 'Node.js e pnpm') "Node ≥ $($S.ReqNode) · pnpm $pnpmReqShown"

    # Node
    Use-LocalNode
    $curNode = Get-NodeVersion
    if ($curNode -and (Compare-Version $curNode $S.ReqNode) -ge 0) {
        Write-Ok "Node.js v$curNode"
    } else {
        Install-Node
        $curNode = Get-NodeVersion
        if (-not $curNode -or (Compare-Version $curNode $S.ReqNode) -lt 0) {
            Stop-Install (T "Node.js $($S.ReqNode)+ still not available. Open a new terminal and retry." "Node.js $($S.ReqNode)+ ainda indisponível. Abra um novo terminal e tente novamente.")
        }
        Write-Ok "Node.js v$curNode" (T 'installed via local download' 'instalado via download local')
    }

    # pnpm (a newer version is fine; an older one or none triggers the installer prompt)
    Use-LocalPnpm
    $pnpmVer = Get-PnpmVersionOf $S.PnpmCmd
    if ($pnpmVer -and (-not $S.ReqPnpm -or (Compare-Version $pnpmVer $S.ReqPnpm) -ge 0)) {
        Report-Pnpm
    } else {
        Install-Pnpm
        if (-not (Get-PnpmVersionOf $S.PnpmCmd)) {
            Stop-Install (T 'pnpm not found after install. Open a new terminal and retry.' 'pnpm não encontrado após a instalação. Abra um novo terminal e tente novamente.')
        }
        Report-Pnpm 'local npm install' 'npm local'
    }

    # 4 ── Dependencies + plugin ───────────────────────────────────────────────
    Write-Section (T 'Setting up' 'Configurando')
    if (-not (Invoke-Pnpm 'Installing dependencies...' 'Instalando dependências...' 'Dependencies installed' 'Dependências instaladas' @('install', '--frozen-lockfile'))) {
        Stop-Install (T 'Dependency installation failed.' 'Falha ao instalar as dependências.')
    }

    $pluginDir  = Join-Path (Join-Path (Join-Path $VencordDir 'src') 'userplugins') $PluginName
    $pluginFile = Join-Path $pluginDir 'index.ts'
    $pluginOk   = $false
    try { New-Item -ItemType Directory -Force -Path $pluginDir | Out-Null; $pluginOk = $true } catch {}
    if ($pluginOk) {
        $pluginOk = Invoke-Fetch $PluginUrl $pluginFile `
            'Downloading VideoGuardBypasser plugin...' 'Baixando o plugin VideoGuardBypasser...' `
            'VideoGuardBypasser plugin installed' 'Plugin VideoGuardBypasser instalado'
    }
    if (-not $pluginOk) { Stop-Install (T 'Plugin download failed.' 'Falha ao baixar o plugin.') }
    if (-not (Test-FileSha256 $pluginFile $PluginSha256)) {
        Remove-Item -LiteralPath $pluginFile -Force -ErrorAction SilentlyContinue
        Stop-Install (T 'Plugin SHA-256 verification failed.' 'Falha na verificação SHA-256 do plugin.')
    }

    # 5 ── Target ──────────────────────────────────────────────────────────────
    Write-Section (T 'Build target' 'Destino da build')
    foreach ($opt in @(@('1', (T 'Discord app' 'App do Discord')), @('2', 'Vesktop'), @('3', (T 'Web (browser)' 'Web (navegador)')))) {
        Write-Host -NoNewline '    '
        Write-Host -NoNewline "$($opt[0]))" -ForegroundColor Cyan
        Write-Host " $($opt[1])"
    }
    Write-Host ''
    Write-Host -NoNewline '  '
    Write-Host -NoNewline '?' -ForegroundColor Yellow
    Write-Host -NoNewline (' ' + (T 'Choose [1/2/3]:' 'Escolha [1/2/3]:') + ' ')
    $choice = $null
    while ($true) {
        $k = Read-Key
        if ($null -eq $k) { Write-Host ''; Stop-Install (T 'No terminal available for input.' 'Nenhum terminal disponível para entrada.') }
        if ($k -match '^[123]$') { $choice = $k; Write-Host $choice; break }
    }
    Write-Host ''

    switch ($choice) {
        '1' {
            if (-not (Invoke-Pnpm 'Building Vencord...' 'Compilando o Vencord...' 'Vencord built' 'Vencord compilado' @('build'))) {
                Stop-Install (T 'Build failed.' 'Falha na build.')
            }
            Write-Info (T 'Running the injector — follow the prompts below.' 'Executando o injetor — siga as instruções abaixo.')
            Write-Host ''
            $ErrorActionPreference = 'Continue'
            & $S.PnpmCmd inject
            $injectRc = $LASTEXITCODE
            $ErrorActionPreference = 'Stop'
            if ($injectRc -ne 0) { Stop-Install (T 'Injection failed.' 'Falha na injeção.') }
            Write-Host ''
            $final = T 'Restart Discord to load the modification.' `
                       'Reinicie o Discord para carregar a modificação.'
        }
        '2' {
            if (-not (Invoke-Pnpm 'Building Vencord...' 'Compilando o Vencord...' 'Vencord built' 'Vencord compilado' @('build'))) {
                Stop-Install (T 'Build failed.' 'Falha na build.')
            }
            Show-DocsLink
            $final = T 'Follow the guide above to use your custom build in Vesktop.' 'Siga o guia acima para usar sua build personalizada no Vesktop.'
        }
        '3' {
            if (-not (Invoke-Pnpm 'Building Vencord for Web...' 'Compilando o Vencord para Web...' 'Vencord (web) built' 'Vencord (web) compilado' @('buildWeb'))) {
                Stop-Install (T 'Build failed.' 'Falha na build.')
            }
            Show-DocsLink
            $final = T 'Follow the guide above to load the extension in your browser.' 'Siga o guia acima para carregar a extensão no seu navegador.'
        }
    }

    # 6 ── Done ────────────────────────────────────────────────────────────────
    $doneMsg = T 'All done! Installation complete.' 'Tudo pronto! Instalação concluída.'
    Write-Host ''
    Write-Host '  ╭──────────────────────────────────────────────╮' -ForegroundColor Green
    Write-Host ("  │  ✔ " + $doneMsg.PadRight(42) + "│") -ForegroundColor Green
    Write-Host '  ╰──────────────────────────────────────────────╯' -ForegroundColor Green
    Write-Host ''
    Write-Info $final
    if ($choice -eq '2' -or $choice -eq '3') {
        Write-Info (T 'If installing on Vesktop or Web, please take a look at:' 'Se estiver instalando no Vesktop ou na Web, consulte:')
        Write-Host '    https://github.com/caiostoduto/VideoGuardBypasser/issues/1' -ForegroundColor Blue
    }
    Write-Host ''
    $S.Finished = $true
    $global:LASTEXITCODE = 0
}
catch {
    if ($_.Exception.Message -ne 'VG_ABORT') {
        Write-Fail (T "Installer failed: $($_.Exception.Message)" "Falha no instalador: $($_.Exception.Message)")
        $global:LASTEXITCODE = 1
        $S.Finished = $true
    }
}
finally {
    if ($S.Interactive) { try { [Console]::CursorVisible = $true } catch {} }
    if (-not $S.Finished) {   # Ctrl+C
        Write-Host ''
        Write-Fail (T 'Cancelled.' 'Cancelado.')
        $global:LASTEXITCODE = 130
    }
    $env:PATH = $originalPath
    Pop-Location
}
