# ── Language & CLI arguments ──────────────────────────────────────────────────
LANG_CODE=""
VENCORD_DIR=""
SHOW_HELP=0
while [ $# -gt 0 ]; do
    case "$1" in
        -h|--help) SHOW_HELP=1; shift ;;
        --lang) LANG_CODE="$2"; shift 2 ;;
        --lang=*) LANG_CODE="${1#*=}"; shift ;;
        --vencord-dir) VENCORD_DIR="$2"; shift 2 ;;
        --vencord-dir=*) VENCORD_DIR="${1#*=}"; shift ;;
        *) shift ;;
    esac
done
VENCORD_DIR="${VENCORD_DIR:-$HOME/Vencord}"
if [ -z "$LANG_CODE" ]; then
    case "${VG_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-en}}}}" in
        pt*|PT*) LANG_CODE="pt" ;;
        *) LANG_CODE="en" ;;
    esac
fi
[ "$LANG_CODE" != "pt" ] && LANG_CODE="en"

# L "english" "português"  → prints the string for the active language
L() { if [ "$LANG_CODE" = "pt" ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }
