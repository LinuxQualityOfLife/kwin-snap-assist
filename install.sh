#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Paulzgi
# SPDX-License-Identifier: MIT
# Install / update / remove the KWin scripts in this repo (KDE Plasma 6).
#
#   ./install.sh                     install or update the two KWin scripts
#   ./install.sh --windows-shortcuts also set Meta+Up = Maximize and free Meta+Down
#   ./install.sh --hold-shortcuts     install only the optional Meta+Arrow hold effect
#   ./install.sh --uninstall-hold-shortcuts remove only that effect
#   ./install.sh --uninstall         stop and remove both scripts and everything they left behind
set -euo pipefail

# CDPATH cleared: with it set, `cd` echoes the directory and REPO would hold it twice.
REPO="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SCRIPTS=(snapassist windows-like-minimize)
# Global shortcuts the scripts register themselves (component "kwin").
SCRIPT_SHORTCUTS=("Snap Assist Close" "WindowsLikeMinimize")
# Settings from System Settings -> KWin Scripts -> configure, stored in kwinrc [Script-<id>].
SCRIPT_SETTINGS=("snapassist:AllScreens" "snapassist:DisabledScreens")

# Shortcuts changed by --windows-shortcuts are recorded here, with their previous
# value, so uninstall can restore exactly those (and only if still unchanged).
STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/kwin-snap-assist"
STATE="$STATE_DIR/shortcuts.state"   # lines: action<TAB>friendly name<TAB>previous keys<TAB>keys we set

# Settings page module (kcm/), built from source and installed for this user only.
KCM_DIR="$HOME/.local/lib/kwin-snap-assist"
KCM_SO="$KCM_DIR/kcm_snapassist.so"
SCRIPTS_DATA="${XDG_DATA_HOME:-$HOME/.local/share}/kwin/scripts"
HOLD_ID=metaarrowhold
HOLD_ROOT="$STATE_DIR/qt-plugins"
HOLD_ENV="${XDG_CONFIG_HOME:-$HOME/.config}/plasma-workspace/env/kwin-snap-assist-hold.sh"

# Key codes (Qt::META | Qt::Key_...)
META_UP=285212691

NO_KWIN_HINT="Can't reach KWin on the session D-Bus. Run this from a terminal inside your Plasma session (not over SSH or as another user)."

# Run kpackagetool6 from outside the repo: given a bare name it would otherwise
# resolve ./snapassist etc. to the local folders here (issue #1).
kpt() { (cd / && kpackagetool6 --type KWin/Script "$@"); }

is_installed() { kpt --list 2>/dev/null | grep -qx "$1"; }

kwin_reachable() {
    gdbus call --session --dest org.kde.KWin --object-path /KWin \
        --method org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1
}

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

# Set keys and check KDE really applied them: kglobalaccel silently ignores a key
# that another action still holds.
set_keys_checked() { # action friendly keys
    set_keys "$1" "$2" "$3" 2>/dev/null &&
        [[ "$(norm "$(get_keys "$1" "$2" 2>/dev/null)")" == "$(norm "$3")" ]]
}

# Other actions (any component) that already use this key, as "Friendly name (component)" lines.
key_users() { # keycode action-to-ignore
    kglobalaccel globalShortcutsByKey "([$1],)" "(0,)" 2>/dev/null |
        grep -oE "\('[^']*', '[^']*', '[^']*', '[^']*'" |
        sed -E "s/^\('([^']*)', '([^']*)', '([^']*)', '([^']*)'/\3\t\1\t\2 (\4)/" |
        awk -F'\t' -v me="$2" '!($1 == "kwin" && $2 == me) { print $3 }'
}

scripting() { # method args...
    gdbus call --session --dest org.kde.KWin --object-path /Scripting \
        --method "org.kde.kwin.Scripting.$1" "${@:2}"
}

reload_kwin() {
    gdbus call --session --dest org.kde.KWin --object-path /KWin \
        --method org.kde.KWin.reconfigure >/dev/null
}

# Replace the state file atomically (temp file + rename); an empty content deletes it.
write_state() { # content
    if [[ -z "$1" ]]; then
        rm -f -- "$STATE" 2>/dev/null || return 1
        rmdir "$STATE_DIR" 2>/dev/null || true
        return 0
    fi
    local tmp="$STATE.tmp.$$"
    { mkdir -p "$STATE_DIR" && printf '%s\n' "$1" > "$tmp" && mv -f "$tmp" "$STATE"; } 2>/dev/null ||
        { rm -f "$tmp" 2>/dev/null; return 1; }
}

# Set a shortcut and record its previous value (the first recorded previous value
# is kept, so repeated installs still restore the original binding).
# Returns 0 = changed (or already as wanted), 1 = state file unusable (stop), 2 = key in use / not applied.
change_shortcut() { # action friendly new-keys [keycode]
    local cur prev existing="" line others users
    cur="$(get_keys "$1" "$2")" || return 1
    [[ "$(norm "$cur")" == "$(norm "$3")" ]] && return 0   # already as wanted: nothing to record
    # KDE would happily bind the key to a second action; don't create such a clash.
    if [[ -n "${4:-}" ]]; then
        users="$(key_users "$4" "$1")"
        if [[ -n "$users" ]]; then
            echo "Not changing '$2': the key is already used by $(paste -sd, <<<"$users" | sed 's/,/, /g')." >&2
            return 2
        fi
    fi
    if [[ -e "$STATE" ]]; then
        existing="$(cat -- "$STATE")" || { echo "Could not read $STATE." >&2; return 1; }
    fi
    line="$(grep "^$1"$'\t' <<<"$existing" | head -n1 || true)"
    prev="$cur"
    [[ -n "$line" ]] && prev="$(cut -f3 <<<"$line")"   # keep the original binding from an earlier install
    others="$(grep -v "^$1"$'\t' <<<"$existing" | grep -v '^$' || true)"

    # Save the restore record first: if that fails, the live shortcut stays untouched.
    write_state "$others${others:+$'\n'}$1"$'\t'"$2"$'\t'"$prev"$'\t'"$3" ||
        { echo "Could not write $STATE." >&2; return 1; }
    if ! set_keys_checked "$1" "$2" "$3"; then
        # Not applied (key taken by another action): drop the record again, so
        # uninstall doesn't think we changed this shortcut.
        write_state "$existing" || echo "Warning: could not undo the record for '$2' in $STATE." >&2
        return 2
    fi
}

# Build the settings page (screen dropdown). Optional: without the build tools the
# script still works and System Settings shows the simple form from config.ui.
build_kcm() {
    local b="$REPO/build/kcm"
    rm -f "$b/build.log"   # don't point the fallback message at an old log
    command -v cmake >/dev/null && command -v c++ >/dev/null || return 1
    mkdir -p "$b" &&
        cmake -S "$REPO/kcm" -B "$b" -DCMAKE_BUILD_TYPE=Release >"$b/build.log" 2>&1 &&
        cmake --build "$b" >>"$b/build.log" 2>&1 &&
        mkdir -p "$KCM_DIR" && install -m 644 "$b/kcm_snapassist.so" "$KCM_SO"
}

# Write a path into the installed metadata's X-KDE-ConfigModule. The path is escaped
# for JSON (\ and ") and then for the sed replacement (\ & and the | delimiter), so a
# home folder like "/home/a&b|c" can't corrupt the file.
set_config_module() { # path metadata-file
    local v="$1"
    v="${v//\\/\\\\}"; v="${v//\"/\\\"}"            # JSON
    v="$(printf '%s' "$v" | sed -e 's/[\\&|]/\\&/g')"   # sed replacement
    sed -i "s|\"X-KDE-ConfigModule\": \"[^\"]*\"|\"X-KDE-ConfigModule\": \"$v\"|" "$2"
}

install_hold_shortcuts() {
    local build="$REPO/build/hold-shortcuts"
    cmake -S "$REPO/hold-shortcuts" -B "$build" -DCMAKE_BUILD_TYPE=Release "$@"
    cmake --build "$build"
    cmake --install "$build" --prefix "$STATE_DIR"

    mkdir -p -- "$(dirname -- "$HOLD_ENV")"
    cat > "$HOLD_ENV" <<'EOF'
# Find the per-user Meta+Arrow effect and its settings module.
snap_assist_plugins="${XDG_DATA_HOME:-$HOME/.local/share}/kwin-snap-assist/qt-plugins"
case ":${QT_PLUGIN_PATH:-}:" in
    *":$snap_assist_plugins:"*) ;;
    *) export QT_PLUGIN_PATH="$snap_assist_plugins${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}" ;;
esac
unset snap_assist_plugins
EOF
    echo "Installed Meta+Arrow Hold Shortcuts. Save your work, then log out and back in."
    echo "Enable the effect and set the hold delay in System Settings -> Desktop Effects."
}

remove_hold_shortcuts() {
    if [[ -f "$HOLD_ENV" || -f "$HOLD_ROOT/kwin/effects/plugins/$HOLD_ID.so" || -f "$HOLD_ROOT/kwin/effects/configs/kcm_$HOLD_ID.so" ]]; then
        if kwin_reachable; then
            gdbus call --session --dest org.kde.KWin --object-path /Effects \
                --method org.kde.kwin.Effects.unloadEffect "$HOLD_ID" >/dev/null || return 1
        fi
        kwriteconfig6 --file kwinrc --group Plugins --key "${HOLD_ID}Enabled" --delete || return 1
        kwriteconfig6 --file kwinrc --group Effect-MetaArrowHold --key HoldDelay --delete || return 1
        rm -f -- "$HOLD_ENV" "$HOLD_ROOT/kwin/effects/plugins/$HOLD_ID.so" \
            "$HOLD_ROOT/kwin/effects/configs/kcm_$HOLD_ID.so" || return 1
        rmdir "$HOLD_ROOT/kwin/effects/plugins" "$HOLD_ROOT/kwin/effects/configs" \
            "$HOLD_ROOT/kwin/effects" "$HOLD_ROOT/kwin" "$HOLD_ROOT" "$STATE_DIR" 2>/dev/null || true
    fi
}

case "${1:-}" in
    --hold-shortcuts)
        install_hold_shortcuts "${@:2}"
        exit 0
        ;;
    --uninstall-hold-shortcuts)
        remove_hold_shortcuts
        echo "Removed Meta+Arrow Hold Shortcuts."
        exit 0
        ;;
    --uninstall)
        # Keep going if a step fails, so everything else is still cleaned up;
        # report what failed at the end.
        status=0
        warn() { echo "$*" >&2; status=1; }
        kwin_reachable || warn "$NO_KWIN_HINT Files are removed anyway; KWin and shortcuts are left for a later run."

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

        # Remove the scripts' settings (an empty [Script-<id>] group disappears with them).
        for entry in "${SCRIPT_SETTINGS[@]}"; do
            kwriteconfig6 --file kwinrc --group "Script-${entry%%:*}" --key "${entry#*:}" --delete ||
                warn "Could not remove the setting ${entry#*:} from kwinrc."
        done

        # Remove the settings page module.
        if [[ -e "$KCM_SO" ]]; then
            rm -f -- "$KCM_SO" || warn "Could not remove $KCM_SO."
        fi
        rmdir "$KCM_DIR" 2>/dev/null || true

        # Remove the scripts' own shortcuts (Esc for the picker, Meta+Down).
        for a in "${SCRIPT_SHORTCUTS[@]}"; do
            kglobalaccel unregister "kwin" "$a" >/dev/null 2>&1 || warn "Could not remove the shortcut '$a'."
        done

        # Undo only what --windows-shortcuts changed. Records that can't be restored
        # yet stay in the file, so a later uninstall can retry them.
        if [[ -e "$STATE" ]]; then
            # Read the whole backup first; if that fails, keep it instead of
            # treating it as empty and deleting it.
            if ! records="$(cat -- "$STATE")"; then
                warn "Could not read $STATE; shortcuts were not restored and the file was kept."
            else
                mapfile -t pending < <(grep -v '^$' <<<"$records" || true)
                # Several passes, so the order in the file doesn't matter: a key that is
                # still taken (e.g. Meta+Up by Maximize) becomes free in an earlier pass.
                for _ in 1 2 3 4 5; do
                    (( ${#pending[@]} )) || break
                    still=() progress=0
                    for rec in "${pending[@]}"; do
                        IFS=$'\t' read -r action friendly prev ours <<<"$rec"
                        if ! cur="$(get_keys "$action" "$friendly" 2>/dev/null)"; then
                            still+=("$rec")
                        elif [[ "$(norm "$cur")" != "$(norm "$ours")" ]]; then
                            echo "Left '$friendly' as it is (it was changed after installing)."; progress=1
                        elif set_keys_checked "$action" "$friendly" "$prev"; then
                            echo "Restored the shortcut '$friendly'."; progress=1
                        else
                            still+=("$rec")
                        fi
                    done
                    pending=("${still[@]+"${still[@]}"}")
                    (( progress )) || break
                done
                for rec in "${pending[@]+"${pending[@]}"}"; do
                    warn "Could not restore the shortcut '$(cut -f2 <<<"$rec")'; will retry on the next uninstall."
                done
                write_state "$(printf '%s\n' "${pending[@]+"${pending[@]}"}" | grep -v '^$' || true)" ||
                    warn "Could not update $STATE."
            fi
        fi

        reload_kwin 2>/dev/null || warn "Could not ask KWin to reload its configuration."
        remove_hold_shortcuts || warn "Could not remove Meta+Arrow Hold Shortcuts."
        (( status == 0 )) || exit "$status"
        echo "Removed Snap Assist and Windows-like Minimize."
        exit 0
        ;;
    ""|--windows-shortcuts) ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
esac

# Everything below talks to KWin; check that first instead of failing halfway.
if ! kwin_reachable; then
    echo "$NO_KWIN_HINT Nothing was changed." >&2
    exit 1
fi

enabled_scripts=()
for s in "${SCRIPTS[@]}"; do
    if is_installed "$s"; then
        kpt --upgrade "$REPO/$s"
    else
        kpt --install "$REPO/$s"
        # Respect an existing explicit setting even if the package was removed.
        if [[ -z "$(kreadconfig6 --file kwinrc --group Plugins --key "${s}Enabled")" ]]; then
            kwriteconfig6 --file kwinrc --group Plugins --key "${s}Enabled" true
        fi
    fi
    if [[ "$(kreadconfig6 --file kwinrc --group Plugins --key "${s}Enabled" --type bool)" == true ]]; then
        enabled_scripts+=("$s")
    fi
done

# Settings page: use the built module (screen dropdown) if possible, else the simple form.
if build_kcm; then
    # Point the installed script at the module by absolute path (it lives outside Qt's plugin dirs).
    set_config_module "$KCM_SO" "$SCRIPTS_DATA/snapassist/metadata.json"
    echo "Settings page: full version (with screen dropdown)."
else
    rm -f -- "$KCM_SO" 2>/dev/null; rmdir "$KCM_DIR" 2>/dev/null || true
    echo "Settings page: simple version (changes there apply after the next login or ./install.sh run)."
    echo "  For the screen dropdown, install cmake, a C++ compiler and the KDE"
    echo "  development packages, then run ./install.sh again:"
    echo "    Fedora: sudo dnf install cmake gcc-c++ extra-cmake-modules kf6-kcmutils-devel"
    echo "    Arch:   sudo pacman -S --needed cmake gcc extra-cmake-modules kcmutils"
    [[ -f "$REPO/build/kcm/build.log" ]] && echo "  (build log: $REPO/build/kcm/build.log)"
fi

status=0
if [[ "${1:-}" == "--windows-shortcuts" ]]; then
    # Meta+Up / Meta+Down are "Quick Tile Top/Bottom" by default: free them,
    # put Maximize on Meta+Up, and leave Meta+Down to the Windows-like Minimize script.
    changes=(
        "Window Quick Tile Top|Quick Tile Window to the Top|@a(ai) []"
        "Window Quick Tile Bottom|Quick Tile Window to the Bottom|@a(ai) []"
        "Window Minimize|Minimise Window|@a(ai) []"
        "Window Maximize|Maximise Window|[([$META_UP],)]|$META_UP"
    )
    done_list=() refused=() skipped=()
    for c in "${changes[@]}"; do
        IFS='|' read -r action friendly keys keycode <<<"$c"
        if (( ${#skipped[@]} )); then skipped+=("$friendly"); continue; fi
        rc=0; change_shortcut "$action" "$friendly" "$keys" "$keycode" || rc=$?
        case $rc in
            0) done_list+=("$friendly") ;;
            2) refused+=("$friendly") ;;
            *) skipped+=("$friendly") ;;   # state file unusable: don't change anything else
        esac
    done
    (( ${#done_list[@]} )) && printf 'Shortcuts set: %s\n' "$(IFS=,; echo "${done_list[*]}" | sed 's/,/, /g')"
    if (( ${#refused[@]} )); then
        printf "Not changed (key already in use): %s\n" "$(IFS=,; echo "${refused[*]}" | sed 's/,/, /g')" >&2
        status=1
    fi
    if (( ${#skipped[@]} )); then
        printf 'Not changed, because the previous values could not be saved: %s\n' "$(IFS=,; echo "${skipped[*]}" | sed 's/,/, /g')" >&2
        status=1
    fi
fi

# Restart the scripts so an update takes effect now: KWin keeps running the
# old code of an already loaded script until it is unloaded.
for s in "${SCRIPTS[@]}"; do
    scripting unloadScript "$s" >/dev/null
done
reload_kwin

# Right after KWin starts, KPackage may still serve a stale plugin list (cached for
# ~20 s), so Scripting.start can succeed without loading the new scripts. Retry.
missing=("${enabled_scripts[@]}")
for _ in $(seq 1 15); do
    scripting start >/dev/null
    missing=()
    for s in "${enabled_scripts[@]}"; do
        [[ "$(scripting isScriptLoaded "$s")" == "(true,)" ]] || missing+=("$s")
    done
    (( ${#missing[@]} == 0 )) && break
    sleep 2
done
if (( ${#missing[@]} )); then
    echo "Installed, but KWin did not load: ${missing[*]}. Log out and back in, or run ./install.sh again." >&2
    exit 1
fi

echo "Installed: ${SCRIPTS[*]}"
if (( ${#enabled_scripts[@]} )); then
    echo "Running: ${enabled_scripts[*]}"
fi
exit "$status"
