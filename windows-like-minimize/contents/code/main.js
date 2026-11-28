// SPDX-FileCopyrightText: 2026 Paulzgi
// SPDX-License-Identifier: MIT
function isMaximized(w) {
    if (w.maximizeMode !== undefined) {
        return w.maximizeMode !== 0;
    }
    // Fallback: compare against the maximize area
    const area = workspace.clientArea(KWin.MaximizeArea, w);
    const g = w.frameGeometry;
    return g.width >= area.width && g.height >= area.height;
}

registerShortcut("WindowsLikeMinimize",
                 "Windows-like Minimize: restore if maximized, otherwise minimize",
                 "Meta+Down",
                 function () {
    const w = workspace.activeWindow;
    if (!w || !w.normalWindow) {
        return;
    }
    if (w.fullScreen) {
        w.fullScreen = false;
    } else if (isMaximized(w)) {
        w.setMaximize(false, false);
    } else if (w.minimizable) {
        w.minimized = true;
    }
});
