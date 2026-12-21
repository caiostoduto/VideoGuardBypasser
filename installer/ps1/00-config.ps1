# ──────────────────────────────────────────────────────────────────────────────
#  Vencord + VideoGuardBypasser installer (Windows PowerShell / PowerShell 7)
#  Instalador do Vencord + VideoGuardBypasser (Windows PowerShell / PowerShell 7)
#  Author / Autor: Caio Stoduto
#  Repository / Repositório: https://github.com/caiostoduto/VideoGuardBypasser
#
#  Usage / Uso:
#    .\install.ps1 [-Language en|pt] [-VencordDir PATH] [-Help | --help]
# ──────────────────────────────────────────────────────────────────────────────
param(
    [string]$Language = '',
    [string]$VencordDir = '',
    [Alias('h')]
    [switch]$Help,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$ExtraArgs = @()
)

if ($ExtraArgs -contains '--help' -or $ExtraArgs -contains '-?' -or $ExtraArgs -contains '/?') {
    $Help = $true
}

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}

$ReleaseTag   = '__RELEASE_TAG__'
$Author       = 'Caio Stoduto'
$RepoUrl      = 'https://github.com/caiostoduto/VideoGuardBypasser'
$IssuesUrl    = "$RepoUrl/issues"
$VencordRepo          = 'https://github.com/Vendicated/Vencord.git'
$VencordInstallerBase = 'https://github.com/Vencord/Installer/releases/latest/download'
$PluginName           = 'videoGuardBypasser'
$PluginUrl    = '__PLUGIN_URL__'
$PluginSha256 = '__PLUGIN_SHA256__'
$DocsUrl      = 'https://docs.vencord.dev/installing/#installing-your-custom-build'

if (-not $VencordDir) { $VencordDir = Join-Path $HOME 'Vencord' }
$VencordDir = [IO.Path]::GetFullPath($VencordDir)
