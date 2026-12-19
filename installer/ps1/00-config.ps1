# ──────────────────────────────────────────────────────────────────────────────
#  Vencord + VideoGuardBypasser installer (Windows PowerShell / PowerShell 7)
#  Instalador do Vencord + VideoGuardBypasser (Windows PowerShell / PowerShell 7)
#
#  Usage / Uso:
#    .\install.ps1 [-Language en|pt] [-VencordDir PATH]
# ──────────────────────────────────────────────────────────────────────────────
param(
    [string]$Language = '',
    [string]$VencordDir = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}

$ReleaseTag   = '__RELEASE_TAG__'
$VencordRepo  = 'https://github.com/Vendicated/Vencord.git'
$PluginName   = 'videoGuardBypasser'
$PluginUrl    = '__PLUGIN_URL__'
$PluginSha256 = '__PLUGIN_SHA256__'
$DocsUrl      = 'https://docs.vencord.dev/installing/#installing-your-custom-build'

if (-not $VencordDir) { $VencordDir = Join-Path $HOME 'Vencord' }
$VencordDir = [IO.Path]::GetFullPath($VencordDir)
