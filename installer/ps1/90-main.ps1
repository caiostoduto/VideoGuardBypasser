# ══════════════════════════════════════════════════════════════════════════════
#  Main
# ══════════════════════════════════════════════════════════════════════════════
if ($Help) {
    Show-Help
    $global:LASTEXITCODE = 0
    return
}

$originalPath = $env:PATH
Push-Location
try {
    if ($S.Interactive) { try { Clear-Host } catch {} }
    Show-Banner

    # 1 ── Git & curl/wget ─────────────────────────────────────────────────────
    Write-Section '1/5' (T 'Checking requirements' 'Verificando requisitos')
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
        Stop-Install `
            (T 'Neither curl.exe nor wget.exe was found in PATH.' 'Nem curl.exe nem wget.exe foram encontrados no PATH.') `
            (T 'Install curl (built into Windows 10/11) or wget, then run this installer again.' `
               'Instale o curl (nativo no Windows 10/11) ou wget e execute este instalador novamente.')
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
    Write-Section '2/5' (T 'Vencord repository' 'Repositório do Vencord') $vencordShow
    if (Test-Path -LiteralPath (Join-Path $VencordDir '.git') -PathType Container) {
        if (Ask-YesNo "Vencord found at $vencordShow. Update it?" "Vencord encontrado em $vencordShow. Atualizar?" $true) {
            if (-not (Invoke-Spin -En 'Updating Vencord...' -Pt 'Atualizando o Vencord...' -Clear `
                    -File $git -ArgList @('-C', $VencordDir, 'pull', '--ff-only'))) {
                Stop-Install `
                    (T "Could not update Vencord at $vencordShow (git pull --ff-only)." `
                       "Não foi possível atualizar o Vencord em $vencordShow (git pull --ff-only).") `
                    (T "Check your internet connection to github.com, or check for local changes / diverged commits in $vencordShow (you can also clean/remove it or pass -VencordDir)." `
                       "Verifique sua conexão com github.com ou se há alterações locais / commits divergentes em $vencordShow (você também pode limpar/remover a pasta ou usar -VencordDir).")
            }
            Write-Ok (T "Vencord at $vencordShow" "Vencord em $vencordShow") (T 'updated' 'atualizado')
        } else {
            Write-Ok (T "Vencord at $vencordShow" "Vencord em $vencordShow") (T 'not updated' 'não atualizado')
        }
    } elseif (Test-Path -LiteralPath $VencordDir) {
        Stop-Install `
            (T "$vencordShow already exists, but it is not a Git repository." `
               "$vencordShow já existe, mas não é um repositório Git.") `
            (T "Move or delete $vencordShow, or re-run with -VencordDir <other-path>." `
               "Mova ou apague $vencordShow, ou execute novamente com -VencordDir <outro-caminho>.")
    } else {
        if (-not (Invoke-Spin -En 'Cloning Vencord...' -Pt 'Clonando o Vencord...' `
                -DoneEn "Vencord cloned to $vencordShow" -DonePt "Vencord clonado em $vencordShow" `
                -File $git -ArgList @('clone', $VencordRepo, $VencordDir))) {
            Stop-Install `
                (T "Failed to clone Vencord from $VencordRepo." "Falha ao clonar o Vencord de $VencordRepo.") `
                (T 'Check your internet connection and verify that Git can access github.com.' `
                   'Verifique sua conexão com a internet e se o Git consegue acessar github.com.')
        }
    }
    try { Set-Location -LiteralPath $VencordDir }
    catch {
        Stop-Install `
            (T "Cannot access directory $vencordShow." "Não foi possível acessar o diretório $vencordShow.") `
            (T 'Check folder permissions and try again.' 'Verifique as permissões da pasta e tente novamente.')
    }

    # 3 ── Node & pnpm (versions from package.json) ────────────────────────────
    if (-not (Test-Path 'package.json')) {
        Stop-Install `
            (T "package.json was not found inside $vencordShow." "package.json não foi encontrado em $vencordShow.") `
            (T 'The Vencord folder looks incomplete or corrupted. Delete it and run this installer again.' `
               'A pasta do Vencord parece incompleta ou corrompida. Apague-a e execute este instalador novamente.')
    }
    $package = Get-Content 'package.json' -Raw | ConvertFrom-Json
    $m = [regex]::Match([string]$package.engines.node, '\d+')
    if ($m.Success) { $S.ReqNode = $m.Value }
    $m = [regex]::Match([string]$package.packageManager, 'pnpm@([^+]+)')
    if ($m.Success) { $S.ReqPnpm = $m.Groups[1].Value }

    $pnpmReqShown = if ($S.ReqPnpm) { $S.ReqPnpm } else { 'latest' }
    Write-Section '3/5' (T 'Node.js & pnpm' 'Node.js e pnpm') "Node ≥ $($S.ReqNode) · pnpm $pnpmReqShown"

    # Node
    Use-LocalNode
    $curNode = Get-NodeVersion
    if ($curNode -and (Compare-Version $curNode $S.ReqNode) -ge 0) {
        Write-Ok "Node.js v$curNode"
    } else {
        Install-Node
        $curNode = Get-NodeVersion
        if (-not $curNode -or (Compare-Version $curNode $S.ReqNode) -lt 0) {
            Stop-Install `
                (T "Node.js $($S.ReqNode)+ is still not available after installation." `
                   "Node.js $($S.ReqNode)+ ainda não está disponível após a instalação.") `
                (T 'Open a new PowerShell window and run this installer again.' `
                   'Abra uma nova janela do PowerShell e execute este instalador novamente.')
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
            Stop-Install `
                (T 'pnpm was not found after installation.' 'pnpm não foi encontrado após a instalação.') `
                (T 'Open a new PowerShell window and run this installer again.' `
                   'Abra uma nova janela do PowerShell e execute este instalador novamente.')
        }
        Report-Pnpm 'local npm install' 'npm local'
    }

    # 4 ── Dependencies + plugin ───────────────────────────────────────────────
    Write-Section '4/5' (T 'Setting up' 'Configurando')
    if (-not (Invoke-Pnpm 'Installing Vencord dependencies...' 'Instalando dependências do Vencord...' 'Dependencies installed' 'Dependências instaladas' @('install', '--frozen-lockfile'))) {
        Stop-Install `
            (T "Failed to install Vencord's npm dependencies (pnpm install --frozen-lockfile)." `
               "Falha ao instalar as dependências do Vencord (pnpm install --frozen-lockfile).") `
            (T "Check your internet connection and the output above. If Vencord's lockfile changed, try updating Vencord first." `
               "Verifique sua conexão com a internet e a saída acima. Se o lockfile do Vencord mudou, tente atualizar o Vencord primeiro.")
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
    if (-not $pluginOk) {
        Stop-Install `
            (T "Failed to download the VideoGuardBypasser plugin from $PluginUrl." `
               "Falha ao baixar o plugin VideoGuardBypasser de $PluginUrl.") `
            (T 'Check your internet connection to GitHub Releases and try again.' `
               'Verifique sua conexão com o GitHub Releases e tente novamente.')
    }
    if (-not (Test-FileSha256 $pluginFile $PluginSha256)) {
        Remove-Item -LiteralPath $pluginFile -Force -ErrorAction SilentlyContinue
        Stop-Install `
            (T 'SHA-256 checksum mismatch for the downloaded VideoGuardBypasser plugin.' `
               'O hash SHA-256 do plugin VideoGuardBypasser baixado não confere.') `
            (T "The file was removed for safety. Re-run the latest installer from $RepoUrl/releases/latest." `
               "O arquivo foi removido por segurança. Execute novamente o instalador mais recente em $RepoUrl/releases/latest.")
    }

    # 5 ── Target ──────────────────────────────────────────────────────────────
    Write-Section '5/5' (T 'Build target' 'Destino da build')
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
        if ($null -eq $k) {
            Write-Host ''
            Stop-Install `
                (T 'No interactive terminal available for input.' 'Nenhum terminal interativo disponível para leitura.') `
                (T 'Run this installer directly from an interactive PowerShell window.' `
                   'Execute este instalador diretamente em uma janela interativa do PowerShell.')
        }
        if ($k -match '^[123]$') { $choice = $k; Write-Host $choice; break }
    }
    Write-Host ''

    switch ($choice) {
        '1' {
            if (-not (Invoke-Pnpm 'Building Vencord...' 'Compilando o Vencord...' 'Vencord built' 'Vencord compilado' @('build'))) {
                Stop-Install `
                    (T 'Vencord build failed (pnpm build).' 'Falha ao compilar o Vencord (pnpm build).') `
                    (T 'Review the compiler output above. If VideoGuardBypasser failed to compile against a new Vencord update, please report it.' `
                       'Verifique a saída do compilador acima. Se o VideoGuardBypasser falhou após uma atualização do Vencord, reporte o erro.')
            }
            $injectorDir = Join-Path (Join-Path $VencordDir 'dist') 'Installer'
            $injectorBin = Join-Path $injectorDir 'VencordInstallerCli.exe'
            New-Item -ItemType Directory -Force -Path $injectorDir | Out-Null
            if (-not (Invoke-Fetch "$VencordInstallerBase/VencordInstallerCli.exe" $injectorBin `
                    'Downloading Vencord injector...' 'Baixando o injetor do Vencord...' `
                    'Vencord injector ready' 'Injetor do Vencord pronto')) {
                Stop-Install `
                    (T 'Failed to download the Vencord injector (VencordInstallerCli.exe).' `
                       'Falha ao baixar o injetor do Vencord (VencordInstallerCli.exe).') `
                    (T "Check your internet connection or run 'pnpm inject' manually inside $vencordShow." `
                       "Verifique sua conexão com a internet ou execute 'pnpm inject' manualmente dentro de $vencordShow.")
            }
            Write-Info (T 'Select your Discord installation below:' 'Selecione sua instalação do Discord abaixo:')
            Write-Host ''
            $prevDataDir = $env:VENCORD_USER_DATA_DIR
            $prevDevInst = $env:VENCORD_DEV_INSTALL
            $ErrorActionPreference = 'Continue'
            try {
                $env:VENCORD_USER_DATA_DIR = $VencordDir
                $env:VENCORD_DEV_INSTALL   = '1'
                & $injectorBin --install
                $injectRc = $LASTEXITCODE
            } finally {
                $env:VENCORD_USER_DATA_DIR = $prevDataDir
                $env:VENCORD_DEV_INSTALL   = $prevDevInst
                $ErrorActionPreference = 'Stop'
            }
            if ($injectRc -ne 0) {
                Stop-Install `
                    (T "Vencord injection failed (exit $injectRc)." "Falha ao injetar o Vencord no Discord (código $injectRc).") `
                    (T "Make sure Discord Desktop is installed and fully closed, then re-run 'pnpm inject' inside $vencordShow." `
                       "Verifique se o Discord Desktop está instalado e fechado, e execute novamente 'pnpm inject' dentro de $vencordShow.")
            }
            Write-Host ''
            $final = T 'Restart Discord to load VideoGuardBypasser.' `
                       'Reinicie o Discord para carregar o VideoGuardBypasser.'
        }
        '2' {
            if (-not (Invoke-Pnpm 'Building Vencord...' 'Compilando o Vencord...' 'Vencord built' 'Vencord compilado' @('build'))) {
                Stop-Install `
                    (T 'Vencord build failed (pnpm build).' 'Falha ao compilar o Vencord (pnpm build).') `
                    (T 'Review the compiler output above. If VideoGuardBypasser failed to compile against a new Vencord update, please report it.' `
                       'Verifique a saída do compilador acima. Se o VideoGuardBypasser falhou após uma atualização do Vencord, reporte o erro.')
            }
            Show-DocsLink
            $final = T 'Follow the guide above to use your custom build in Vesktop.' 'Siga o guia acima para usar sua build personalizada no Vesktop.'
        }
        '3' {
            if (-not (Invoke-Pnpm 'Building Vencord for Web...' 'Compilando o Vencord para Web...' 'Vencord (web) built' 'Vencord (web) compilado' @('buildWeb'))) {
                Stop-Install `
                    (T 'Vencord web build failed (pnpm buildWeb).' 'Falha ao compilar o Vencord para Web (pnpm buildWeb).') `
                    (T 'Review the compiler output above. If VideoGuardBypasser failed to compile against a new Vencord update, please report it.' `
                       'Verifique a saída do compilador acima. Se o VideoGuardBypasser falhou após uma atualização do Vencord, reporte o erro.')
            }
            Show-DocsLink
            $final = T 'Follow the guide above to load the extension in your browser.' 'Siga o guia acima para carregar a extensão no seu navegador.'
        }
    }

    # 6 ── Done ────────────────────────────────────────────────────────────────
    $doneMsg = '✦ ' + (T 'All done! Installation complete.' 'Tudo pronto! Instalação concluída.')
    Write-Host ''
    Write-Host "  $doneMsg" -ForegroundColor Green
    Write-Host "    $RepoUrl" -ForegroundColor DarkGray
    Write-Host ''
    Write-Info $final
    if ($choice -eq '2' -or $choice -eq '3') {
        Write-Info (T 'If installing on Vesktop or Web, please take a look at:' 'Se estiver instalando no Vesktop ou na Web, consulte:')
        Write-Host "    $RepoUrl/issues/1" -ForegroundColor Blue
    }
    Write-Host ''
    $S.Finished = $true
    $global:LASTEXITCODE = 0
}
catch {
    if ($_.Exception.Message -ne 'VG_ABORT') {
        Write-Fail (T "Unexpected installer error: $($_.Exception.Message)" "Erro inesperado no instalador: $($_.Exception.Message)")
        Write-Host ("    " + (T 'Need help?' 'Precisa de ajuda?') + " $IssuesUrl") -ForegroundColor DarkGray
        Write-Host ''
        $global:LASTEXITCODE = 1
        $S.Finished = $true
    }
}
finally {
    if ($S.Interactive) { try { [Console]::CursorVisible = $true } catch {} }
    if (-not $S.Finished) {   # Ctrl+C
        Write-Host ''
        Write-Fail (T 'Installation cancelled by user.' 'Instalação cancelada pelo usuário.')
        $global:LASTEXITCODE = 130
    }
    $env:PATH = $originalPath
    Pop-Location
}
