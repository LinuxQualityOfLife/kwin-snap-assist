# kwin-snap-assist

Windows-style window snapping for **KDE Plasma 6** (KWin, Wayland), as two small KWin scripts.

## Features

### Snap Assist

Snap a window to a **half** or a **quarter** of the screen, by dragging it to an edge or corner or with `Meta+←` / `Meta+→`. The empty area then shows live previews of your other windows. Click one, and it snaps into that area.

- **Halves:** snap a window left, and the picker fills the right half (and the other way round).
- **Quarters:** snap a window into a corner, and the picker fills the other three quarters one by one: first the one beside it, then the one above or below it, then the diagonal one.
- The picker keeps going until the screen is full. Windows that already fill a half or quarter count as part of the layout and aren't offered again.
- **To close the picker** without choosing, click anywhere outside a preview or press `Esc`. It also closes by itself when you move, resize, maximize or minimize the snapped window.

By default, the picker shows the windows on the same screen and virtual desktop, minimized ones included.

### Windows-like Minimize

`Meta+↓` works like on Windows. On a maximized or fullscreen window, it restores the window to its normal size. On a normal window, it minimizes it.

### Meta+Arrow Hold Shortcuts

Tap `Meta+↑` or `Meta+↓` to run the existing KDE shortcut on release. Hold either chord for the configured delay to run its corresponding `Meta+Page Up` or `Meta+Page Down` shortcut once. With KDE's defaults, a tap tiles to the top or bottom and a hold maximizes or minimizes. The original Page Up and Page Down shortcuts still work.

The hold effect works with the Snap Assist picker switched off. To switch off an installed picker, uncheck **Snap Assist** in **System Settings → Window Management → KWin Scripts**. Updates preserve that choice.

The hold effect requires KWin 6.8 or newer on Wayland and is installed separately. On Arch or CachyOS, the installed KWin package provides the KWin headers. Install any missing build dependencies first.

```bash
sudo pacman -S --needed cmake gcc extra-cmake-modules kcmutils vulkan-headers
./install.sh --hold-shortcuts
```

Save your work, then log out and back in once so Plasma can discover the effect. In **System Settings → Desktop Effects**, enable **Meta+Arrow Hold Shortcuts** and use its configure button to set **Hold delay**. The default is 350 ms. Changes to the delay apply to the next key press.

Rebuild the effect with `./install.sh --hold-shortcuts` after updating KWin. To remove the effect by itself, run `./install.sh --uninstall-hold-shortcuts`.

## Install

You need Plasma 6. Tested on Plasma 6.8 with Wayland.

```bash
git clone https://github.com/Paulzgi/kwin-snap-assist.git
cd kwin-snap-assist
./install.sh
```

**Windows shortcuts (optional):** add `--windows-shortcuts` to also put Maximize on `Meta+↑` and free `Meta+↓` for the minimize script. This takes `Meta+↑` / `Meta+↓` away from KDE's "Quick Tile Top/Bottom".

```bash
./install.sh --windows-shortcuts
```

**Settings page with screen dropdown (optional):** `install.sh` builds it for you if these build tools are installed. Without them, everything else still works, and you get a simpler settings form.

```bash
sudo dnf install cmake gcc-c++ extra-cmake-modules kf6-kcmutils-devel   # Fedora
sudo pacman -S --needed cmake gcc extra-cmake-modules kcmutils          # Arch / CachyOS
```

## Settings

Open **System Settings → Window Management → KWin Scripts** and click the configure button next to *Snap Assist*.

- **Show picker on:** tick the screens where the picker should open. Snapping itself works on every screen.
- **Include windows from other screens:** also offer windows from your other monitors. A picked window is moved to the screen where you snapped.

Changes apply right away. In the simpler form (without the build tools), you type the screen names instead, for example `HDMI-A-1` from `kscreen-doctor -o`. Changes there only apply after the next login or after running `./install.sh` again.

You can also switch each script on or off on the same page.

## Update and uninstall

**To update,** pull the latest version and run `./install.sh` again. The new version takes effect right away.

**To uninstall,** run:

```bash
./install.sh --uninstall
```

This removes both scripts, the optional hold effect, and their settings. If you installed with `--windows-shortcuts`, every shortcut it changed goes back to its previous value. Shortcuts you changed yourself afterwards are left alone. Only the cloned repo is left.

## Notes

- KWin doesn't send keyboard input to windows created by scripts. So while the picker is open, Snap Assist registers a temporary KWin shortcut for `Esc` and releases it when the picker closes.
- The click that closes the picker doesn't reach the window below. To type in the snapped window, click it once more.
- `--windows-shortcuts` stores the previous shortcut values in `~/.local/share/kwin-snap-assist/shortcuts.state`, so uninstall can restore them.
- KWin caches QML files until you log out. That's why `main.qml` is only a small loader that loads `SnapAssist.qml` fresh, so updates take effect without logging out.

## License

MIT, see [LICENSE](LICENSE).

The settings page in `kcm/` links against Qt and KDE Frameworks (KCMUtils, KConfig, KCoreAddons), which are licensed under the LGPL. That's compatible with MIT. None of their code is included in this repository, and the settings page is built on your own machine.
