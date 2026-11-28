#!/usr/bin/env bash
# Install / update / remove the KWin scripts in this repo (KDE Plasma 6).
#
#   ./install.sh                     install or update both scripts and enable them
#   ./install.sh --windows-shortcuts also set Meta+Up = Maximize and free Meta+Down
#   ./install.sh --uninstall         stop and remove both scripts and everything they left behind
set -euo pipefail

# CDPATH cleared: with it set, `cd` echoes the directory and REPO would hold it twice.
REPO="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SCRIPTS=(snapassist windows-like-minimize)
# Global shortcuts the scripts register in kglobalshortcutsrc (component "kwin").
SCRIPT_SHORTCUTS=("Snap Assist Close" "WindowsLikeMinimize")

# Key codes (Qt::META | Qt::Key_...)
META_UP=285212691 META_DOWN=285212693 META_PGUP=285212694 META_PGDOWN=285212695

# Run kpackagetool6 from outside the repo: given a bare name it would otherwise
# resolve ./snapassist etc. to the local folders here (issue #1).
kpt() { (cd / && kpackagetool6 --type KWin/Script "$@"); }

is_installed() { kpt --list 2>/dev/null | grep -qx "$1"; }

kglobalaccel_set() { # action-id friendly-name keys-variant
    gdbus call --session --dest org.kde.kglobalaccel --object-path /kglobalaccel \
        --method org.kde.KGlobalAccel.setForeignShortcutKeys \
        "['kwin','$1','KWin','$2']" "$3" >/dev/null
}

kglobalaccel_unregister() { # action-id
    gdbus call --session --dest org.kde.kglobalaccel --object-path /kglobalaccel \
        --method org.kde.KGlobalAccel.unregister "kwin" "$1" >/dev/null
}

scripting() { # method args...
    gdbus call --session --dest org.kde.KWin --object-path /Scripting \
        --method "org.kde.kwin.Scripting.$1" "${@:2}"
}

reload_kwin() {
    gdbus call --session --dest org.kde.KWin --object-path /KWin \
        --method org.kde.KWin.reconfigure >/dev/null
}

case "${1:-}" in
    --uninstall)
        # Keep going if a step fails, so everything else is still cleaned up;
        # report what failed at the end.
        status=0
        warn() { echo "$*" >&2; status=1; }

        for s in "${SCRIPTS[@]}"; do
            # KWin keeps running a loaded script even after its files are gone and
            # it's disabled, so stop it explicitly (issue #6).
            scripting unloadScript "$s" >/dev/null 2>&1 ||
                warn "Could not stop $s in KWin; it may keep running until you log out and back in."
            kwriteconfig6 --file kwinrc --group Plugins --key "${s}Enabled" --delete
            if is_installed "$s"; then
                kpt --remove "$s" ||
                    warn "Could not remove $s (files remain in ${XDG_DATA_HOME:-$HOME/.local/share}/kwin/scripts/)."
            fi
        done

        # Remove the scripts' own shortcuts (Esc for the picker, Meta+Down).
        for a in "${SCRIPT_SHORTCUTS[@]}"; do
            kglobalaccel_unregister "$a" 2>/dev/null || warn "Could not remove the shortcut '$a'."
        done

        # Undo --windows-shortcuts (recognised by Maximize sitting on Meta+Up):
        # put Meta+Up/Down back on Quick Tile Top/Bottom, as in a default Plasma.
        if kreadconfig6 --file kglobalshortcutsrc --group kwin --key "Window Maximize" | grep -q '^Meta+Up,'; then
            { kglobalaccel_set "Window Maximize"          "Maximise Window"                 "[([$META_PGUP],)]" &&
              kglobalaccel_set "Window Minimize"          "Minimise Window"                 "[([$META_PGDOWN],)]" &&
              kglobalaccel_set "Window Quick Tile Top"    "Quick Tile Window to the Top"    "[([$META_UP],)]" &&
              kglobalaccel_set "Window Quick Tile Bottom" "Quick Tile Window to the Bottom" "[([$META_DOWN],)]"
            } 2>/dev/null && echo "Restored the default Meta+Up/Down/PgUp/PgDown shortcuts." ||
                warn "Could not restore the default Meta+Up/Down shortcuts."
        fi

        reload_kwin 2>/dev/null || warn "Could not ask KWin to reload its configuration."
        (( status == 0 )) || exit "$status"
        echo "Removed Snap Assist and Windows-like Minimize."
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
    kglobalaccel_set "Window Maximize"          "Maximise Window"                 "[([$META_UP],)]"
    echo "Shortcuts: Meta+Up = Maximize, Meta+Down = restore / minimize."
fi

# Restart the scripts so an update takes effect now: KWin keeps running the
# old code of an already loaded script until it is unloaded.
for s in "${SCRIPTS[@]}"; do
    scripting unloadScript "$s" >/dev/null
done
reload_kwin
scripting start >/dev/null
echo "Installed and enabled: ${SCRIPTS[*]}"
echo "If Meta+Down does nothing, assign it to 'Windows-like Minimize' in System Settings -> Shortcuts -> KWin."
