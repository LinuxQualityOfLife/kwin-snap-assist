// SPDX-FileCopyrightText: 2026 Paulzgi
// SPDX-License-Identifier: MIT
// Thin loader: KWin caches main.qml, so the real code lives in SnapAssist.qml
// and is loaded with a cache-busting query so edits apply on script reload.
import QtQuick
Loader {
    source: Qt.resolvedUrl("SnapAssist.qml") + "?t=" + Date.now()
    onStatusChanged: if (status === Loader.Error) console.warn("SNAPASSIST failed to load SnapAssist.qml")
}
