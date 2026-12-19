#!/usr/bin/env bash

# Deprecated stub kept so old raw.githubusercontent.com links show a helpful message
# instead of failing with a 404.

NEW_CMD="curl -fsSL https://github.com/caiostoduto/VideoGuardBypasser/releases/latest/download/install.sh | bash"

case "${LC_ALL:-${LANG:-}}" in
    pt*|PT*)
        printf '\n' >&2
        printf 'Este instalador em main/install.sh foi descontinuado.\n' >&2
        printf 'O instalador agora é distribuído via GitHub Releases. Use o novo comando:\n\n' >&2
        printf '  %s\n\n' "$NEW_CMD" >&2
        ;;
    *)
        printf '\n' >&2
        printf 'This installer at main/install.sh is deprecated.\n' >&2
        printf 'Installers are now published via GitHub Releases. Run the new command instead:\n\n' >&2
        printf '  %s\n\n' "$NEW_CMD" >&2
        ;;
esac

exit 1
