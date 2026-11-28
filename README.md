# kwin-snap-assist

Windows-style window snapping for **KDE Plasma 6** (KWin, Wayland), as two small KWin scripts.

## Snap Assist

Snap a window to the left or right half of the screen, by dragging it to the edge or with
`Meta+←` / `Meta+→`. The empty half then shows live previews of your other windows.

- **Click a preview** and that window snaps into the empty half.
- **Click anywhere else**, press **Keep as is**, or press **Esc** to close the picker and leave everything as it is.
- The picker also closes by itself if the snapped window is moved, resized, maximized or minimized.

Only windows on the same monitor and virtual desktop are shown, minimized ones included.

## Windows-like Minimize

`Meta+↓` works like on Windows:

- On a **maximized or fullscreen** window, it restores the window to its normal size.
- On a **normal** window, it minimizes it.

## Install

Requires Plasma 6 (`kpackagetool6`, `kwriteconfig6`, `gdbus`). Tested on Plasma 6.8 / Wayland.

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

Run `./install.sh` again to update. To remove both scripts:

```bash
./install.sh --uninstall
```

You can also turn each script on or off under **System Settings → Window Management → KWin Scripts**.

## Notes

- KWin never sends keyboard input to windows created by scripts. So while the picker is open,
  Snap Assist registers a temporary KWin shortcut for `Esc` and releases it as soon as the picker closes.
- KWin caches QML files until you log out. That's why `main.qml` is only a small loader that pulls in
  `SnapAssist.qml` fresh each time, so updates take effect without logging out.
- The click that closes the picker is used up by the picker. To start typing in the snapped window after closing it, click the window once more.

## License

MIT
