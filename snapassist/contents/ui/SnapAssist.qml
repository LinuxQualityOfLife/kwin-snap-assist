// SPDX-FileCopyrightText: 2026 Paulzgi
// SPDX-License-Identifier: MIT
// Snap Assist for KWin (Plasma 6)
// After a window is snapped to a half or a quarter, shows the other windows
// in the next empty zone, until the screen is filled. Click one to snap it there. Click anywhere else or press Esc to cancel.

import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinC   // not "KWin": that name is the script engine's global (readConfig etc.)
import org.kde.plasma.components as PC3

Item {
    id: root

    property var snapped: null        // the window that started the layout
    property string anchorZone: ""    // zone of that window ("left", "tl", ...)
    property string target: ""        // zone the picker is filling right now
    property rect targetRect: Qt.rect(0, 0, 0, 0)
    property bool suppress: false     // true while we snap the chosen window ourselves
    property bool chainPending: false // after a pick, look for the next free zone
    property var windowList: []

    readonly property int maximizeArea: (KWinC.Workspace.MaximizeArea !== undefined) ? KWinC.Workspace.MaximizeArea : 2
    readonly property int tolerance: 40

    // The screen is split into four cells; halves cover two of them.
    readonly property var zoneCells: ({
        left: ["tl", "bl"], right: ["tr", "br"], top: ["tl", "tr"], bottom: ["bl", "br"],
        tl: ["tl"], tr: ["tr"], bl: ["bl"], br: ["br"]
    })
    readonly property var oppositeHalf: ({ left: "right", right: "left", top: "bottom", bottom: "top" })
    // For a quarter: fill the side neighbour first, then the one above/below, then the diagonal.
    readonly property var quarterOrder: ({
        tl: ["tr", "bl", "br"], tr: ["tl", "br", "bl"],
        bl: ["br", "tl", "tr"], br: ["bl", "tr", "tl"]
    })

    function isQuarter(z) { return z.length === 2; }

    function zoneRect(z, a) {
        const hw = Math.floor(a.width / 2), hh = Math.floor(a.height / 2);
        switch (z) {
        case "left":   return Qt.rect(a.x, a.y, hw, a.height);
        case "right":  return Qt.rect(a.x + a.width - hw, a.y, hw, a.height);
        case "top":    return Qt.rect(a.x, a.y, a.width, hh);
        case "bottom": return Qt.rect(a.x, a.y + a.height - hh, a.width, hh);
        case "tl":     return Qt.rect(a.x, a.y, hw, hh);
        case "tr":     return Qt.rect(a.x + a.width - hw, a.y, hw, hh);
        case "bl":     return Qt.rect(a.x, a.y + a.height - hh, hw, hh);
        case "br":     return Qt.rect(a.x + a.width - hw, a.y + a.height - hh, hw, hh);
        }
        return Qt.rect(0, 0, 0, 0);
    }

    // Which zone a window currently fills exactly, or "".
    function zoneOf(w) {
        if (!w || w.fullScreen || w.minimized) return "";
        const a = KWinC.Workspace.clientArea(maximizeArea, w);
        // Prefer the tile KWin assigned: a slow client may not have resized yet.
        const g = w.tile ? w.tile.absoluteGeometry : w.frameGeometry;
        for (const z in zoneCells) {
            const r = zoneRect(z, a);
            if (Math.abs(g.x - r.x) <= tolerance && Math.abs(g.y - r.y) <= tolerance &&
                Math.abs(g.width - r.width) <= tolerance && Math.abs(g.height - r.height) <= tolerance)
                return z;
        }
        return "";
    }

    function onCurrentDesktop(w) {
        if (w.onAllDesktops) return true;
        const ds = w.desktops || [];
        for (let i = 0; i < ds.length; ++i)
            if (ds[i] === KWinC.Workspace.currentDesktop) return true;
        return false;
    }

    // A normal window on the current desktop, on any screen.
    function pickable(w) {
        return w && w.normalWindow && !w.skipTaskbar && !w.skipSwitcher &&
               w.caption !== "Snap Assist" && onCurrentDesktop(w);
    }

    // A window on the snapped window's screen (counts for the layout there).
    function relevant(w) {
        return pickable(w) && w.output === snapped.output;
    }

    // Setting: screens where the picker doesn't open (connector or model name,
    // comma-separated, case-insensitive). Snapping itself is left to KWin as usual.
    function pickerDisabledOn(output) {
        if (!output) return false;
        let list = "";
        try { list = String(KWin.readConfig("DisabledScreens", "")); } catch (e) { return false; }
        const names = [output.name, output.model, (output.manufacturer + " " + output.model)]
            .filter(n => n).map(n => String(n).trim().toLowerCase());
        return list.split(",").map(n => n.trim().toLowerCase()).filter(n => n)
                   .some(n => names.indexOf(n) >= 0);
    }

    // Setting from System Settings -> KWin Scripts -> Snap Assist (configure).
    // Read on every use, so a change applies without restarting the script.
    function allScreens() {
        try { return KWin.readConfig("AllScreens", false) === true; } catch (e) { return false; }
    }

    // Cells already covered by snapped windows on this screen/desktop.
    function occupiedCells() {
        const occ = {};
        for (const w of KWinC.Workspace.stackingOrder) {
            if (!relevant(w) && w !== snapped) continue;
            const z = zoneOf(w);
            if (z) for (const c of zoneCells[z]) occ[c] = true;
        }
        return occ;
    }

    // Next zone to offer, based on how the layout was started.
    function nextTarget() {
        const occ = occupiedCells();
        const free = z => zoneCells[z].every(c => !occ[c]);
        if (!isQuarter(anchorZone)) {
            const opp = oppositeHalf[anchorZone];
            if (free(opp)) return opp;
            for (const c of zoneCells[opp]) if (!occ[c]) return c;   // other half partly used
            return "";
        }
        for (const c of quarterOrder[anchorZone]) if (!occ[c]) return c;
        return "";
    }

    // Windows to offer: everything on this screen that isn't already part of the
    // layout; with "all screens" on, also every window on the other screens.
    function candidates() {
        const list = [];
        const all = allScreens();
        const order = KWinC.Workspace.stackingOrder;
        for (let i = order.length - 1; i >= 0; --i) {   // topmost first
            const w = order[i];
            if (w === snapped || !pickable(w)) continue;
            if (w.output === snapped.output) {
                if (zoneOf(w) !== "") continue;      // already part of this layout
            } else if (!all) {
                continue;
            }
            list.push(w);
        }
        return list;
    }

    function offerNext() {
        target = nextTarget();
        if (target === "") return;
        let c = [];
        try { c = candidates(); } catch (e) { console.warn("SNAPASSIST candidates error", e); }
        if (c.length === 0) return;
        windowList = c;
        targetRect = zoneRect(target, KWinC.Workspace.clientArea(maximizeArea, snapped));
        try { overlay.open(); } catch (e) { console.warn("SNAPASSIST open error", e); }
    }

    function check() {
        if (suppress) return;
        const w = KWinC.Workspace.activeWindow;
        if (!w || !w.normalWindow) return;
        if (w.move || w.resize) return;          // still dragging
        const z = zoneOf(w);
        if (z === "") return;
        if (pickerDisabledOn(w.output)) return;   // switched off for this screen
        snapped = w;
        anchorZone = z;
        offerNext();
    }

    property var chosen: null
    property var chosenOutput: null
    property rect chosenRect: Qt.rect(0, 0, 0, 0)

    function choose(w) {
        overlay.close();
        suppress = true;
        chosen = w;
        chosenOutput = snapped.output;
        chosenRect = targetRect;
        chainPending = true;
        // Start the timers first, so the picker is re-enabled even if a call below throws.
        verifyTimer.restart();
        suppressTimer.restart();
        try {
            if (w.minimized) w.minimized = false;
            // Bring the window to the snapped window's monitor first, so KWin's
            // quick tile (which works on the window's current screen) tiles it there.
            if (w.output !== chosenOutput) KWinC.Workspace.sendClientToScreen(w, chosenOutput);
            // Clear any old tile: otherwise KWin combines it with the new zone
            // (e.g. a top-tiled window picked for the right half becomes top-right),
            // or moves an already right-tiled window to the next monitor.
            if (w.tile) w.tile = null;
            KWinC.Workspace.activeWindow = w;
            if (KWinC.Workspace.activeWindow === w) {
                const slot = {
                    left: "slotWindowQuickTileLeft", right: "slotWindowQuickTileRight",
                    top: "slotWindowQuickTileTop", bottom: "slotWindowQuickTileBottom",
                    tl: "slotWindowQuickTileTopLeft", tr: "slotWindowQuickTileTopRight",
                    bl: "slotWindowQuickTileBottomLeft", br: "slotWindowQuickTileBottomRight"
                }[target];
                KWinC.Workspace[slot]();
            }
            stopIfTiled();     // quick tile is usually applied right away
        } catch (e) {
            console.warn("SNAPASSIST choose error", e);
        }
    }

    function near(a, b) {
        return a && b && Math.abs(a.x - b.x) <= tolerance && Math.abs(a.y - b.y) <= tolerance &&
               Math.abs(a.width - b.width) <= tolerance && Math.abs(a.height - b.height) <= tolerance;
    }

    function hasTargetTile(w) {
        return w && w.tile && w.output === chosenOutput && near(w.tile.absoluteGeometry, chosenRect);
    }

    // Once KWin has given the window the intended tile, the snap worked: stop the
    // safety net. The client may still be resizing (slow Wayland redraw), and any
    // later tiling command by the user must win over our check.
    function stopIfTiled() {
        if (chosen && hasTargetTile(chosen)) {
            chosen = null;
            verifyTimer.stop();
        }
    }

    // Safety net, only if the intended tile was never assigned (activation failed,
    // or quick tile sent the window to another screen): put the window there directly.
    function verifyChoice() {
        const w = chosen;
        chosen = null;
        if (!w || w.deleted) return;
        try {
            if (w.output !== chosenOutput) KWinC.Workspace.sendClientToScreen(w, chosenOutput);
            const r = chosenRect;
            if (!hasTargetTile(w)) {
                // Drop the wrong tile so KWin doesn't keep acting on it, then place directly.
                if (w.tile) w.tile = null;
                if (!near(w.frameGeometry, r)) {
                    if (w.maximizeMode !== undefined && w.maximizeMode !== 0) w.setMaximize(false, false);
                    w.frameGeometry = r;
                }
            }
            // No activeWindow change here: the user may already have moved on.
        } catch (e) {
            console.warn("SNAPASSIST verify error", e);
        }
    }

    Timer { id: checkTimer; interval: 250; onTriggered: root.check() }
    Timer { id: openGuard; interval: 400 }
    Timer { id: focusTimer; interval: 150; onTriggered: overlay.focusOverlay() }
    // Watch the picked window until the snap is confirmed or the user takes over.
    Connections {
        target: root.chosen
        ignoreUnknownSignals: true
        function onTileChanged() { root.stopIfTiled(); }
        function onInteractiveMoveResizeStarted() { root.chosen = null; verifyTimer.stop(); }
    }

    Timer { id: verifyTimer; interval: 350; onTriggered: root.verifyChoice() }
    Timer {
        id: suppressTimer; interval: 800
        onTriggered: {
            root.suppress = false;
            if (root.chainPending) { root.chainPending = false; root.offerNext(); }
        }
    }

    // Watch the active window (the one being dragged / snapped with Meta+Arrow)
    Connections {
        target: KWinC.Workspace.activeWindow
        ignoreUnknownSignals: true
        function onQuickTileModeChanged() { checkTimer.restart(); }
        function onTileChanged() { checkTimer.restart(); }
        function onInteractiveMoveResizeFinished() { checkTimer.restart(); }
        function onFrameGeometryChanged() { if (!root.suppress && !overlay.visible) checkTimer.restart(); }
    }

    // Close if the snapped window moves away
    Connections {
        target: overlay.visible ? root.snapped : null
        ignoreUnknownSignals: true
        function onInteractiveMoveResizeStarted() { overlay.close(); }
        function onClosed() { overlay.close(); }
        function onMinimizedChanged() { overlay.close(); }
        function onFullScreenChanged() { overlay.close(); }
        function onMaximizedChanged() { overlay.close(); }
        function onFrameGeometryChanged() { if (!openGuard.running) overlay.close(); }
    }

    Connections {
        target: KWinC.Workspace
        function onCurrentDesktopChanged() { overlay.close(); }
        function onWindowActivated(w) {
            if (overlay.visible && !openGuard.running && w && w.normalWindow && w.caption !== "Snap Assist")
                overlay.close();
        }
    }

    // KWin never gives keyboard input to script windows, so Esc is a KWin
    // shortcut that only exists (and grabs Esc) while the picker is visible.
    Loader {
        active: overlay.visible
        sourceComponent: KWinC.ShortcutHandler {
            name: "Snap Assist Close"
            text: "Snap Assist: close picker"
            sequence: "Escape"
            onActivated: overlay.close()
        }
    }

    // Full-screen, transparent window: the picker sits on the free half,
    // a click anywhere outside a window card closes it.
    Window {
        id: overlay
        title: "Snap Assist"
        flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
        color: "transparent"

        property rect pickerRect: Qt.rect(0, 0, 0, 0)

        property rect fullRect: Qt.rect(0, 0, 0, 0)

        // Pin the overlay to the snapped window's monitor. Setting only x/y is not
        // enough on Wayland: Qt may otherwise put a new window on a default screen.
        function place() {
            const f = fullRect;
            const screens = Qt.application.screens;
            for (let i = 0; i < screens.length; ++i) {
                if (screens[i].virtualX === f.x && screens[i].virtualY === f.y) {
                    if (screen !== screens[i]) screen = screens[i];
                    break;
                }
            }
            x = f.x; y = f.y; width = f.width; height = f.height;
        }

        function open() {
            fullRect = KWinC.Workspace.clientArea(4 /* FullScreenArea */, root.snapped);
            pickerRect = Qt.rect(root.targetRect.x - fullRect.x, root.targetRect.y - fullRect.y,
                                 root.targetRect.width, root.targetRect.height);
            place();
            openGuard.restart();
            show();
            place();           // again after show, in case it was moved on mapping
            placeTimer.restart();
            raise();
            requestActivate();
            content.forceActiveFocus();
            Qt.callLater(focusOverlay);
            focusTimer.restart();
        }
        function focusOverlay() {
            if (!visible) return;
            requestActivate();
            content.forceActiveFocus();
        }
        Timer { id: placeTimer; interval: 100; onTriggered: if (overlay.visible && (overlay.x !== overlay.fullRect.x || overlay.y !== overlay.fullRect.y)) overlay.place() }

        function close() { if (visible) hide(); root.windowList = []; }

        onActiveChanged: if (!active && visible && !openGuard.running) close()

        Item {
            id: content
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: overlay.close()

            Shortcut {
                sequences: ["Escape"]
                context: Qt.WindowShortcut
                onActivated: overlay.close()
            }

            // Click anywhere that isn't a window card = cancel
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: overlay.close()
            }

            Rectangle {
                id: picker
                x: overlay.pickerRect.x + Kirigami.Units.smallSpacing
                y: overlay.pickerRect.y + Kirigami.Units.smallSpacing
                width: overlay.pickerRect.width - 2 * Kirigami.Units.smallSpacing
                height: overlay.pickerRect.height - 2 * Kirigami.Units.smallSpacing
                radius: Kirigami.Units.cornerRadius * 2
                color: Qt.alpha(Kirigami.Theme.backgroundColor, 0.92)
                border.width: 1
                border.color: Qt.alpha(Kirigami.Theme.textColor, 0.15)

            MouseArea {   // empty space in the picker (header area etc.) = cancel
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: overlay.close()
            }

            Row {
                id: header
                z: 1
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.topMargin: Kirigami.Units.gridUnit
                spacing: Kirigami.Units.largeSpacing
                PC3.Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Choose a window for this side"
                }
                PC3.Button {
                    text: "Keep as is"
                    icon.name: "dialog-cancel"
                    onClicked: overlay.close()
                    PC3.ToolTip.text: "Close without choosing (Esc)"
                    PC3.ToolTip.visible: hovered
                    PC3.ToolTip.delay: Kirigami.Units.toolTipDelay
                }
            }

            Flickable {
                id: flick
                anchors.fill: parent
                anchors.margins: Kirigami.Units.gridUnit
                anchors.topMargin: header.height + Kirigami.Units.gridUnit * 2
                contentWidth: width
                contentHeight: Math.max(height, flow.implicitHeight)
                clip: true
                interactive: flow.implicitHeight > height

                MouseArea {   // empty space between/around the cards = cancel
                    width: flick.contentWidth
                    height: flick.contentHeight
                    acceptedButtons: Qt.AllButtons
                    onPressed: overlay.close()
                }

                Flow {
                    id: flow
                    width: parent.width
                    y: Math.max(0, (flick.height - implicitHeight) / 2)
                    spacing: Kirigami.Units.gridUnit

                    readonly property int cols: Math.max(1, Math.min(3, Math.ceil(Math.sqrt(root.windowList.length))))
                    readonly property real cardWidth: Math.min(Kirigami.Units.gridUnit * 18,
                                                               (width - spacing * (cols - 1)) / cols)
                    leftPadding: Math.max(0, (width - (cols * cardWidth + (cols - 1) * spacing)) / 2)

                    Repeater {
                        model: root.windowList
                        delegate: Rectangle {
                            id: card
                            required property var modelData
                            readonly property var win: modelData
                            width: flow.cardWidth
                            height: thumbBox.height + captionRow.height + Kirigami.Units.largeSpacing * 3
                            radius: Kirigami.Units.cornerRadius * 2
                            color: hover.hovered ? Qt.alpha(Kirigami.Theme.highlightColor, 0.25) : Qt.alpha(Kirigami.Theme.textColor, 0.06)
                            border.width: hover.hovered ? 2 : 0
                            border.color: Kirigami.Theme.highlightColor

                            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                            // MouseArea (not TapHandler) so the press is taken here and
                            // doesn't fall through to the "click outside = close" areas below
                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton
                                onClicked: root.choose(card.win)
                            }

                            Row {
                                id: captionRow
                                x: Kirigami.Units.largeSpacing
                                y: Kirigami.Units.largeSpacing
                                width: parent.width - 2 * Kirigami.Units.largeSpacing
                                spacing: Kirigami.Units.smallSpacing
                                Kirigami.Icon {
                                    source: card.win ? card.win.icon : ""
                                    width: Kirigami.Units.iconSizes.small
                                    height: width
                                }
                                Text {
                                    width: parent.width - Kirigami.Units.iconSizes.small - parent.spacing
                                    // Windows from another screen get its name, e.g. "Firefox — HDMI-A-1"
                                    text: !card.win ? "" : (card.win.output !== root.snapped.output && card.win.output
                                          ? card.win.caption + " — " + card.win.output.name : card.win.caption)
                                    color: Kirigami.Theme.textColor
                                    elide: Text.ElideRight
                                }
                            }

                            Item {
                                id: thumbBox
                                x: Kirigami.Units.largeSpacing
                                anchors.top: captionRow.bottom
                                anchors.topMargin: Kirigami.Units.largeSpacing
                                width: parent.width - 2 * Kirigami.Units.largeSpacing
                                height: {
                                    const g = card.win ? card.win.frameGeometry : null;
                                    const ratio = (g && g.width > 0) ? g.height / g.width : 0.6;
                                    return Math.min(width * Math.max(0.4, Math.min(ratio, 1.2)), Kirigami.Units.gridUnit * 14);
                                }
                                KWinC.WindowThumbnail {
                                    anchors.fill: parent
                                    wId: card.win ? card.win.internalId : ""
                                }
                            }
                        }
                    }
                }
            }
            }
        }
    }
}
