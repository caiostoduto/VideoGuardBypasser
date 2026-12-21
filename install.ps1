# Deprecated stub kept so old raw.githubusercontent.com links show a helpful message
# instead of failing with a 404.
# Author / Autor: Caio Stoduto
# Repository / Repositório: https://github.com/caiostoduto/VideoGuardBypasser

try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

$author  = 'Caio Stoduto'
$repoUrl = 'https://github.com/caiostoduto/VideoGuardBypasser'
$newCmd  = "irm $repoUrl/releases/latest/download/install.ps1 | iex"
$isPt    = [System.Globalization.CultureInfo]::CurrentUICulture.Name -like 'pt*'

$subtitle = if ($isPt) { "Instalador descontinuado  ·  por $author" } else { "Deprecated installer  ·  by $author" }
$msg1     = if ($isPt) { 'Este instalador em main/install.ps1 foi descontinuado.' } else { 'This installer at main/install.ps1 is deprecated.' }
$msg2     = if ($isPt) { 'Os instaladores agora são publicados via GitHub Releases. Execute o novo comando:' } else { 'Installers are now published via GitHub Releases. Run the new command instead:' }

Write-Host ''
Write-Host '         ✦' -ForegroundColor Cyan

Write-Host -NoNewline '       ·   ·   ' -ForegroundColor DarkGray
Write-Host -NoNewline '✧' -ForegroundColor Magenta
Write-Host -NoNewline '    '
Write-Host 'Vencord  ×  VideoGuardBypasser' -ForegroundColor Cyan

Write-Host -NoNewline '      '
Write-Host -NoNewline '✦' -ForegroundColor Magenta
Write-Host -NoNewline '  ·  ' -ForegroundColor DarkGray
Write-Host -NoNewline '✦' -ForegroundColor Cyan
Write-Host "       $subtitle" -ForegroundColor DarkGray

Write-Host -NoNewline '         ·   ·      ' -ForegroundColor DarkGray
Write-Host $repoUrl -ForegroundColor Blue

Write-Host -NoNewline '       '
Write-Host -NoNewline '✧' -ForegroundColor Yellow
Write-Host '   ˚' -ForegroundColor DarkGray
Write-Host ''

Write-Host -NoNewline '  ! ' -ForegroundColor Yellow
Write-Host $msg1 -ForegroundColor White
Write-Host "    $msg2" -ForegroundColor DarkGray
Write-Host ''
Write-Host "    $newCmd" -ForegroundColor Cyan
Write-Host ''

# Use `return` instead of `exit 1` so `irm ... | iex` does not close the user's PowerShell window.
return
