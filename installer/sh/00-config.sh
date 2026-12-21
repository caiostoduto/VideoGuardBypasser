#!/usr/bin/env bash
# ──────────────────────────────────────────────────────────────────────────────
#  Vencord + VideoGuardBypasser installer (Linux / macOS)
#  Instalador do Vencord + VideoGuardBypasser (Linux / macOS)
#  Author / Autor: Caio Stoduto
#  Repository / Repositório: https://github.com/caiostoduto/VideoGuardBypasser
#
#  Usage / Uso:
#    ./install.sh [--lang en|pt] [--vencord-dir PATH]
# ──────────────────────────────────────────────────────────────────────────────

RELEASE_TAG="__RELEASE_TAG__"
AUTHOR="Caio Stoduto"
REPO_URL="https://github.com/caiostoduto/VideoGuardBypasser"
ISSUES_URL="$REPO_URL/issues"
VENCORD_REPO="https://github.com/Vendicated/Vencord.git"
VENCORD_INSTALLER_BASE="https://github.com/Vencord/Installer/releases/latest/download"
PLUGIN_NAME="videoGuardBypasser"
PLUGIN_URL="__PLUGIN_URL__"
PLUGIN_SHA256="__PLUGIN_SHA256__"
DOCS_URL="https://docs.vencord.dev/installing/#installing-your-custom-build"
