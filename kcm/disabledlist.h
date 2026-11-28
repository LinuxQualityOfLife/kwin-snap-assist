// SPDX-FileCopyrightText: 2026 Paulzgi
// SPDX-License-Identifier: MIT
//
// The rule for saving "Show picker on": which entries go into DisabledScreens.
// Kept separate from the settings page so it can be tested without real monitors.

#pragma once

#include <QList>
#include <QString>
#include <QStringList>

struct ScreenRow {
    QString name;      // connector name, e.g. "DP-2" (or the saved entry for a not-connected row)
    QStringList saved; // saved entries this screen was matched by, e.g. {"U2720Q"}
    bool ticked = true;
};

// - A saved entry (e.g. a model name) is kept while every screen it matches stays unticked,
//   so it keeps working when the monitor is plugged into another port.
// - If any screen matched by that entry is ticked, the entry is dropped (it would still switch
//   that screen off), and the screens that stay unticked are stored by connector name instead.
// - A newly unticked screen is stored by connector name. No duplicates.
inline QStringList disabledEntries(const QList<ScreenRow> &rows)
{
    QStringList blocked; // entries that match a ticked screen
    for (const ScreenRow &r : rows) {
        if (r.ticked) blocked << r.saved;
    }

    QStringList off;
    auto add = [&off](const QString &v) {
        if (!v.isEmpty() && !off.contains(v, Qt::CaseInsensitive)) off << v;
    };
    for (const ScreenRow &r : rows) {
        if (r.ticked) continue;
        bool covered = false; // still switched off by a kept entry
        for (const QString &e : r.saved) {
            if (!blocked.contains(e, Qt::CaseInsensitive)) {
                add(e);
                covered = true;
            }
        }
        if (!covered) add(r.name);
    }
    return off;
}
