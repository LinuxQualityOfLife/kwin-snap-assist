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
# Global shortcuts the scripts register themselves (component "kwin").
SCRIPT_SHORTCUTS=("Snap Assist Close" "WindowsLikeMinimize")

# Shortcuts changed by --windows-shortcuts are recorded here, with their previous
# value, so uninstall can restore exactly those (and only if still unchanged).
STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/kwin-snap-assist"
STATE="$STATE_DIR/shortcuts.state"   # lines: action<TAB>friendly name<TAB>previous keys<TAB>keys we set

# Key codes (Qt::META | Qt::Key_...)
META_UP=285212691

# Run kpackagetool6 from outside the repo: given a bare name it would otherwise
# resolve ./snapassist etc. to the local folders here (issue #1).
kpt() { (cd / && kpackagetool6 --type KWin/Script "$@"); }

is_installed() { kpt --list 2>/dev/null | grep -qx "$1"; }

kglobalaccel() { # method args...
    gdbus call --session --dest org.kde.kglobalaccel --object-path /kglobalaccel \
        --method "org.kde.KGlobalAccel.$1" "${@:2}"
}

# Current keys of a kwin action, as a GVariant a(ai) usable for set_keys again.
# Read from kglobalaccel itself: kglobalshortcutsrc is written with a delay.
get_keys() { # action friendly
    kglobalaccel shortcutKeys "['kwin','$1','KWin','$2']" | sed -E 's/^\((.*),\)$/\1/'
}

set_keys() { # action friendly keys-variant
    kglobalaccel setForeignShortcutKeys "['kwin','$1','KWin','$2']" "$3" >/dev/null
}

# Normalise for comparison: "[([285212691, 0, 0, 0],)]" == "[([285212691],)]", "@a(ai) []" == "[]".
norm() { sed -e 's/@a(ai) //' -e 's/, 0//g' -e 's/ //g' <<<"$1"; }

scripting() { # method args...
    gdbus call --session --dest org.kde.KWin --object-path /Scripting \
        --method "org.kde.kwin.Scripting.$1" "${@:2}"
}

reload_kwin() {
    gdbus call --session --dest org.kde.KWin --object-path /KWin \
        --method org.kde.KWin.reconfigure >/dev/null
}

# Set a shortcut and record its previous value (the first recorded previous value
# is kept, so repeated installs still restore the original binding).
change_shortcut() { # action friendly new-keys
    local cur prev
    cur="$(get_keys "$1" "$2")"
    [[ "$(norm "$cur")" == "$(norm "$3")" ]] && return 0   # already as wanted: nothing to record
    prev="$cur"
    if [[ -f "$STATE" ]] && grep -q "^$1"$'\t' "$STATE"; then
        prev="$(grep "^$1"$'\t' "$STATE" | head -n1 | cut -f3)"
    fi
    set_keys "$1" "$2" "$3"
    mkdir -p "$STATE_DIR"
    { [[ -f "$STATE" ]] && grep -v "^$1"$'\t' "$STATE" || true; } > "$STATE.tmp"
    printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$prev" "$3" >> "$STATE.tmp"
    mv "$STATE.tmp" "$STATE"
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
            kwriteconfig6 --file kwinrc --group Plugins --key "${s}Enabled" --delete ||
                warn "Could not remove the ${s}Enabled entry from kwinrc."
            if is_installed "$s"; then
                kpt --remove "$s" ||
                    warn "Could not remove $s (files remain in ${XDG_DATA_HOME:-$HOME/.local/share}/kwin/scripts/)."
            fi
        done

        # Remove the scripts' own shortcuts (Esc for the picker, Meta+Down).
        for a in "${SCRIPT_SHORTCUTS[@]}"; do
            kglobalaccel unregister "kwin" "$a" >/dev/null 2>&1 || warn "Could not remove the shortcut '$a'."
        done

        # Undo only what --windows-shortcuts changed. Each record is dropped once
        # restored; failed ones stay so a later uninstall can retry them.
        if [[ -f "$STATE" ]]; then
            : > "$STATE.tmp"
            while IFS=$'\t' read -r action friendly prev ours; do
                [[ -n "$action" ]] || continue
                cur="$(get_keys "$action" "$friendly" 2>/dev/null)" || {
                    warn "Could not read the shortcut '$friendly'; will retry on the next uninstall."
                    printf '%s\t%s\t%s\t%s\n' "$action" "$friendly" "$prev" "$ours" >> "$STATE.tmp"; continue; }
                if [[ "$(norm "$cur")" != "$(norm "$ours")" ]]; then
                    echo "Left '$friendly' as it is (it was changed after installing)."
                elif set_keys "$action" "$friendly" "$prev" 2>/dev/null &&
                     [[ "$(norm "$(get_keys "$action" "$friendly" 2>/dev/null)")" == "$(norm "$prev")" ]]; then
                    echo "Restored the shortcut '$friendly'."
                else
                    warn "Could not restore the shortcut '$friendly'; will retry on the next uninstall."
                    printf '%s\t%s\t%s\t%s\n' "$action" "$friendly" "$prev" "$ours" >> "$STATE.tmp"
                fi
            done < <(tac "$STATE")   # newest first: Maximize frees Meta+Up before Quick Tile Top gets it back
            if [[ -s "$STATE.tmp" ]]; then
                mv "$STATE.tmp" "$STATE"
            else
                rm -f "$STATE.tmp" "$STATE"
                rmdir "$STATE_DIR" 2>/dev/null || true
            fi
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
    change_shortcut "Window Quick Tile Top"    "Quick Tile Window to the Top"    "@a(ai) []"
    change_shortcut "Window Quick Tile Bottom" "Quick Tile Window to the Bottom" "@a(ai) []"
    change_shortcut "Window Minimize"          "Minimise Window"                 "@a(ai) []"
    change_shortcut "Window Maximize"          "Maximise Window"                 "[([$META_UP],)]"
    echo "Shortcuts: Meta+Up = Maximize, Meta+Down = restore / minimize."
fi

# Restart the scripts so an update takes effect now: KWin keeps running the
# old code of an already loaded script until it is unloaded.
for s in "${SCRIPTS[@]}"; do
    scripting unloadScript "$s" >/dev/null
done
reload_kwin

# Right after KWin starts, KPackage may still serve a stale plugin list (cached for
# ~20 s), so Scripting.start can succeed without loading the new scripts. Retry.
missing=("${SCRIPTS[@]}")
for _ in $(seq 1 15); do
    scripting start >/dev/null
    missing=()
    for s in "${SCRIPTS[@]}"; do
        [[ "$(scripting isScriptLoaded "$s")" == "(true,)" ]] || missing+=("$s")
    done
    (( ${#missing[@]} == 0 )) && break
    sleep 2
done
if (( ${#missing[@]} )); then
    echo "Installed, but KWin did not load: ${missing[*]}. Log out and back in, or run ./install.sh again." >&2
    exit 1
fi

echo "Installed and running: ${SCRIPTS[*]}"
echo "If Meta+Down does nothing, assign it to 'Windows-like Minimize' in System Settings -> Shortcuts -> KWin."
