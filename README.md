# kwin-snap-assist

Windows-style window snapping for **KDE Plasma 6** (KWin, Wayland), as two small KWin scripts.

## Snap Assist

Snap a window to a **half** or a **quarter** of the screen, by dragging it to an edge or corner or with
`Meta+←` / `Meta+→`. The next empty area then shows live previews of your other windows.

- **Click a preview** and that window snaps into that area. If there is still free space, the picker
  moves on to the next empty area until the screen is full.
- **Halves:** snap a window left and the picker fills the right half (and the other way round).
- **Quarters:** snap a window into a corner and the picker fills the remaining three quarters one by one:
  first the one beside it, then the one above or below it, then the diagonal one. The result is a 4-way split.
- Windows that already fill a half or quarter count as part of the layout. They aren't offered again, and the
  space they cover is skipped.
- **Click anywhere else**, press **Keep as is**, or press **Esc** to close the picker and leave everything as it is.
- The picker also closes by itself if the first snapped window is moved, resized, maximized or minimized.

By default only windows on the same monitor and virtual desktop are shown, minimized ones included.

**Settings:** under **System Settings → Window Management → KWin Scripts**, click the configure button next to
*Snap Assist*:

- **Show picker on:** a dropdown with every connected screen. Untick a screen and the picker no longer opens there
  (snapping itself still works). Switched-off screens that aren't connected right now stay in the list.
- **Include windows from other screens:** also offer windows from your other monitors (labelled with the screen
  name). A picked window is moved to the monitor where you snapped.

The settings page is a small C++ module that `install.sh` builds for you, and changes there apply right away. Without
the build tools, the scripts still work and the page falls back to a simpler form, where you type screen names instead
of ticking them. KDE's simple form doesn't tell KWin about changes, so there they apply after the next login, or after
running `./install.sh` again.

## Windows-like Minimize

`Meta+↓` works like on Windows:

- On a **maximized or fullscreen** window, it restores the window to its normal size.
- On a **normal** window, it minimizes it.

## Install

Requires Plasma 6 (`kpackagetool6`, `kwriteconfig6`, `gdbus`). Tested on Plasma 6.8 / Wayland.

For the full settings page (screen dropdown), also install the build tools before running `install.sh`:

```bash
sudo dnf install cmake gcc-c++ extra-cmake-modules kf6-kcmutils-devel   # Fedora
sudo pacman -S --needed cmake gcc extra-cmake-modules kcmutils          # Arch / CachyOS
```

```bash
git clone https://github.com/Paulzgi/kwin-snap-assist.git
cd kwin-snap-assist
./install.sh
```

To also get the Windows shortcuts, with `Meta+↑` to maximize and `Meta+↓` freed for the minimize script, run:

```bash
./install.sh --windows-shortcuts
```

This removes the default "Quick Tile Top/Bottom" bindings from `Meta+↑` / `Meta+↓`.

Run `./install.sh` again to update. It also restarts the scripts, so the update takes effect right away.

To remove both scripts:

```bash
./install.sh --uninstall
```

This stops both scripts in the running KWin and deletes their files and the settings page module. It also removes their settings in
`kwinrc` (including the Snap Assist settings) and their shortcuts (`Esc` for the picker, `Meta+↓`). If `--windows-shortcuts` was used, every shortcut it
changed goes back to the value it had before. `--windows-shortcuts` records those values in
`~/.local/share/kwin-snap-assist/shortcuts.state`. A shortcut you changed yourself afterwards is left alone, and a plain
install never touches your shortcuts. Only the cloned repo is left.

> **Installed with `--windows-shortcuts` before this version?** Older installers didn't record your previous
> shortcuts, so uninstall can't restore them automatically. Reset them under **System Settings → Shortcuts → KWin**
> ("Maximise Window", "Minimise Window", "Quick Tile Window to the Top/Bottom"). Alternatively, reset them there
> first and then run `./install.sh --windows-shortcuts` again with this version, so it records them.

You can also turn each script on or off under **System Settings → Window Management → KWin Scripts**.

## Notes

- KWin never sends keyboard input to windows created by scripts. So while the picker is open,
  Snap Assist registers a temporary KWin shortcut for `Esc` and releases it as soon as the picker closes.
- KWin caches QML files until you log out. That's why `main.qml` is only a small loader that pulls in
  `SnapAssist.qml` fresh each time, so updates take effect without logging out.
- The click that closes the picker is used up by the picker. To start typing in the snapped window after closing it, click the window once more.

## License

MIT, see [LICENSE](LICENSE).

The settings page module in `kcm/` links against Qt and KDE Frameworks (KCMUtils, KConfig, KCoreAddons), which are
licensed under the LGPL. That's compatible with MIT. None of their code is included in this repository, and the module
is built on your own machine by `install.sh`.
