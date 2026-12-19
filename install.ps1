# Deprecated stub kept so old raw.githubusercontent.com links show a helpful message
# instead of failing with a 404.

$newCmd = 'irm https://github.com/caiostoduto/VideoGuardBypasser/releases/latest/download/install.ps1 | iex'
$isPt = [System.Globalization.CultureInfo]::CurrentUICulture.Name -like 'pt*'

Write-Host ''
if ($isPt) {
    Write-Host 'Este instalador em main/install.ps1 foi descontinuado.' -ForegroundColor Yellow
    Write-Host 'O instalador agora é distribuído via GitHub Releases. Use o novo comando:'
} else {
    Write-Host 'This installer at main/install.ps1 is deprecated.' -ForegroundColor Yellow
    Write-Host 'Installers are now published via GitHub Releases. Run the new command instead:'
}
Write-Host ''
Write-Host "  $newCmd" -ForegroundColor Cyan
Write-Host ''

# Use `return` instead of `exit 1` so `irm ... | iex` does not close the user's PowerShell window.
return
