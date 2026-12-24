# ── Language & CLI arguments ──────────────────────────────────────────────────
LANG_CODE=""
VENCORD_DIR=""
SHOW_HELP=0
MISSING_VALUE=""   # option given last without its value; reported once helpers are loaded
while [ $# -gt 0 ]; do
    case "$1" in
        -h|--help) SHOW_HELP=1; shift ;;
        --lang|--vencord-dir)
            if [ $# -lt 2 ]; then MISSING_VALUE="$1"; break; fi
            if [ "$1" = "--lang" ]; then LANG_CODE="$2"; else VENCORD_DIR="$2"; fi
            shift 2 ;;
        --lang=*) LANG_CODE="${1#*=}"; shift ;;
        --vencord-dir=*) VENCORD_DIR="${1#*=}"; shift ;;
        *) shift ;;
    esac
done
VENCORD_DIR="${VENCORD_DIR:-$HOME/Vencord}"
# Make it absolute: the installer later changes into this directory and keeps using the path
case "$VENCORD_DIR" in /*) ;; *) VENCORD_DIR="$PWD/$VENCORD_DIR" ;; esac
if [ -z "$LANG_CODE" ]; then
    case "${VG_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-en}}}}" in
        pt*|PT*) LANG_CODE="pt" ;;
        *) LANG_CODE="en" ;;
    esac
fi
[ "$LANG_CODE" != "pt" ] && LANG_CODE="en"

# L "english" "português"  → prints the string for the active language
L() { if [ "$LANG_CODE" = "pt" ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }
