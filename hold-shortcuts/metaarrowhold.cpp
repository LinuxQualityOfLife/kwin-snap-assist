// SPDX-License-Identifier: MIT

#include "settings.h"

#include <effect/effect.h>
#include <effect/effecthandler.h>
#include <input.h>
#include <input_event.h>
#include <keyboard_input.h>
#include <wayland_server.h>
#include <workspace.h>

#include <KConfigGroup>
#include <QScopedValueRollback>
#include <QTimer>

#include <array>
#include <optional>

namespace KWin
{
namespace
{
// Replayed shortcuts go through KWin's regular shortcut filter. If no global
// action is bound, the replay stops here so no synthetic key reaches an app.
class StopShortcutReplay : public InputEventFilter
{
public:
    explicit StopShortcutReplay(KeyboardKeyEvent *const &replayedEvent)
        : InputEventFilter(InputFilterOrder::Effects)
        , m_replayedEvent(replayedEvent)
    {
        input()->installInputEventFilter(this);
    }

    bool keyboardKey(KeyboardKeyEvent *event) override
    {
        return event == m_replayedEvent;
    }

private:
    KeyboardKeyEvent *const &m_replayedEvent;
};
}

class MetaArrowHoldEffect : public Effect, public InputEventFilter
{
    Q_OBJECT

public:
    MetaArrowHoldEffect()
        : InputEventFilter(InputFilterOrder::GlobalShortcut)
        , m_stopReplay(m_replayedEvent)
    {
        for (auto &shortcut : m_shortcuts) {
            shortcut.timer.setSingleShot(true);
            shortcut.timer.setTimerType(Qt::PreciseTimer);
            connect(&shortcut.timer, &QTimer::timeout, this, [this, &shortcut] {
                if (input()->modifiersRelevantForGlobalShortcuts() == Qt::MetaModifier) {
                    resolve(shortcut, shortcut.pageKey);
                }
            });
        }
        connect(effects, &EffectsHandler::screenAboutToLock, this, [this] {
            for (auto &shortcut : m_shortcuts) {
                shortcut.timer.stop();
                shortcut.press.reset();
            }
        });
        reconfigure(ReconfigureAll);
        // KWin inserts at the front of the given priority, before its shortcut filter.
        input()->installInputEventFilter(this);
    }

    static bool supported()
    {
        return input() && waylandServer();
    }

    void reconfigure(ReconfigureFlags) override
    {
        effects->config()->reparseConfiguration();
        const KConfigGroup config(effects->config(), MetaArrowHold::configGroup);
        m_delay = MetaArrowHold::clampDelay(config.readEntry(MetaArrowHold::delayKey, MetaArrowHold::defaultDelay));
    }

    bool keyboardKey(KeyboardKeyEvent *event) override
    {
        if (event == m_replayedEvent) {
            return false;
        }
        if (event->state == KeyboardKeyState::Released && event->key == Qt::Key_Meta
            && event->modifiersRelevantForGlobalShortcuts != Qt::MetaModifier) {
            // The chord ends when either key is released.
            for (auto &shortcut : m_shortcuts) {
                resolveRelease(shortcut, event->timestamp);
            }
            return false;
        }

        for (auto &shortcut : m_shortcuts) {
            if (shortcut.press && shortcut.press->nativeScanCode == event->nativeScanCode) {
                if (event->state == KeyboardKeyState::Released) {
                    resolveRelease(shortcut, event->timestamp);
                    shortcut.press.reset();
                }
                return true;
            }
            if (event->key == shortcut.arrowKey && event->state == KeyboardKeyState::Pressed
                && event->modifiersRelevantForGlobalShortcuts == Qt::MetaModifier && shortcutsAllowed()) {
                shortcut.press = *event;
                shortcut.resolved = false;
                shortcut.timer.start(m_delay);
                input()->keyboard()->addFilteredKey(event->nativeScanCode);
                return true;
            }
        }
        return false;
    }

private:
    struct Shortcut {
        Qt::Key arrowKey;
        Qt::Key pageKey;
        QTimer timer{nullptr};
        std::optional<KeyboardKeyEvent> press;
        bool resolved = false;
    };

    static bool shortcutsAllowed()
    {
        return !waylandServer()->isScreenLocked() && !waylandServer()->isKeyboardShortcutsInhibited()
            && !workspace()->globalShortcutsDisabled();
    }

    void resolveRelease(Shortcut &shortcut, std::chrono::microseconds time)
    {
        if (!shortcut.press || shortcut.resolved) {
            return;
        }
        const auto elapsed = time - shortcut.press->timestamp;
        resolve(shortcut, elapsed >= std::chrono::milliseconds(shortcut.timer.interval())
                    ? shortcut.pageKey : shortcut.arrowKey);
    }

    void resolve(Shortcut &shortcut, Qt::Key key)
    {
        if (!shortcut.press || shortcut.resolved) {
            return;
        }
        shortcut.timer.stop();
        shortcut.resolved = true;
        if (!shortcutsAllowed()) {
            return;
        }

        // Keep the original scan code so KWin accounts for the consumed physical
        // key. The global shortcut filter matches the Qt key and modifiers.
        auto event = *shortcut.press;
        event.key = key;
        event.device = nullptr;
        QScopedValueRollback replay(m_replayedEvent, &event);
        input()->processFilters(&InputEventFilter::keyboardKey, &event);
        event.state = KeyboardKeyState::Released;
        input()->processFilters(&InputEventFilter::keyboardKey, &event);
    }

    int m_delay = MetaArrowHold::defaultDelay;
    std::array<Shortcut, 2> m_shortcuts{{
        {.arrowKey = Qt::Key_Up, .pageKey = Qt::Key_PageUp},
        {.arrowKey = Qt::Key_Down, .pageKey = Qt::Key_PageDown},
    }};
    KeyboardKeyEvent *m_replayedEvent = nullptr;
    StopShortcutReplay m_stopReplay;
};

KWIN_EFFECT_FACTORY_SUPPORTED(MetaArrowHoldEffect, "metadata.json", return MetaArrowHoldEffect::supported();)
}

#include "metaarrowhold.moc"
