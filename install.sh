#!/usr/bin/env bash
# Install / update / remove the KWin scripts in this repo (KDE Plasma 6).
#
#   ./install.sh                     install or update both scripts and enable them
#   ./install.sh --windows-shortcuts also set Meta+Up = Maximize and free Meta+Down
#   ./install.sh --uninstall         disable and remove both scripts
set -euo pipefail

# CDPATH cleared: with it set, `cd` echoes the directory and REPO would hold it twice.
REPO="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SCRIPTS=(snapassist windows-like-minimize)

# Run kpackagetool6 from outside the repo: given a bare name it would otherwise
# resolve ./snapassist etc. to the local folders here (issue #1).
kpt() { (cd / && kpackagetool6 --type KWin/Script "$@"); }

is_installed() { kpt --list 2>/dev/null | grep -qx "$1"; }

kglobalaccel_set() { # component action-id friendly-name keys-variant
    gdbus call --session --dest org.kde.kglobalaccel --object-path /kglobalaccel \
        --method org.kde.KGlobalAccel.setForeignShortcutKeys \
        "['kwin','$1','KWin','$2']" "$3" >/dev/null
}

reload_kwin() {
    gdbus call --session --dest org.kde.KWin --object-path /KWin \
        --method org.kde.KWin.reconfigure >/dev/null
}

case "${1:-}" in
    --uninstall)
        # Keep going if one removal fails, so the other script is still removed
        # and KWin is reloaded; report the failure at the end.
        failed=()
        for s in "${SCRIPTS[@]}"; do
            kwriteconfig6 --file kwinrc --group Plugins --key "${s}Enabled" false
            if is_installed "$s"; then
                kpt --remove "$s" || failed+=("$s")
            fi
        done
        status=0
        if (( ${#failed[@]} )); then
            echo "Could not remove: ${failed[*]} (disabled, but files remain in ${XDG_DATA_HOME:-$HOME/.local/share}/kwin/scripts/)." >&2
            status=1
        fi
        if ! reload_kwin; then
            echo "Could not ask KWin to reload; the scripts may keep running until you log out and back in." >&2
            status=1
        fi
        (( status == 0 )) || exit "$status"
        echo "Removed. You may want to restore Meta+Up/Down in System Settings -> Shortcuts -> KWin."
        exit 0
        ;;
    ""|--windows-shortcuts) ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
esac

for s in "${SCRIPTS[@]}"; do
    if is_installed "$s"; then
        kpt --upgrade "$REPO/$s"
    else
        kpt --install "$REPO/$s"
    fi
    kwriteconfig6 --file kwinrc --group Plugins --key "${s}Enabled" true
done

if [[ "${1:-}" == "--windows-shortcuts" ]]; then
    # Meta+Up / Meta+Down are "Quick Tile Top/Bottom" by default: free them,
    # put Maximize on Meta+Up, and leave Meta+Down to the Windows-like Minimize script.
    kglobalaccel_set "Window Quick Tile Top"    "Quick Tile Window to the Top"    "@a(ai) []"
    kglobalaccel_set "Window Quick Tile Bottom" "Quick Tile Window to the Bottom" "@a(ai) []"
    kglobalaccel_set "Window Minimize"          "Minimise Window"                 "@a(ai) []"
    kglobalaccel_set "Window Maximize"          "Maximise Window"                 "[([285212691],)]" # Meta+Up
    echo "Shortcuts: Meta+Up = Maximize, Meta+Down = restore / minimize."
fi

reload_kwin
echo "Installed and enabled: ${SCRIPTS[*]}"
echo "If Meta+Down does nothing, assign it to 'Windows-like Minimize' in System Settings -> Shortcuts -> KWin."
