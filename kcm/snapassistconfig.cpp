// SPDX-FileCopyrightText: 2026 Paulzgi
// SPDX-License-Identifier: MIT
// Settings page for the Snap Assist KWin script.
//
// Shown by System Settings -> Window Management -> KWin Scripts -> Snap Assist (configure).
// Stores its values where the script reads them: kwinrc, group [Script-snapassist]
//   AllScreens      bool    offer windows from all screens
//   DisabledScreens string  comma-separated screen names where the picker doesn't open

#include <KCModule>
#include <KConfigGroup>
#include <KPluginFactory>
#include <KSharedConfig>

#include <QCheckBox>
#include <QComboBox>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QEvent>
#include <QFormLayout>
#include <QGuiApplication>
#include <QHBoxLayout>
#include <QKeyEvent>
#include <QLabel>
#include <QListView>
#include <QMouseEvent>
#include <QScreen>
#include <QStandardItemModel>
#include <QStyleOptionComboBox>
#include <QStylePainter>
#include <QToolButton>
#include <QToolTip>

namespace
{
constexpr auto kGroup = "Script-snapassist";
constexpr int NameRole = Qt::UserRole + 1;  // screen name as the script matches it (e.g. "eDP-1")
constexpr int SavedRole = Qt::UserRole + 2; // the entries it was saved as (e.g. "U2720Q"), kept on save

QString screenLabel(const QScreen *s)
{
    const QString name = s->name();
    const QString desc = QStringLiteral("%1 %2").arg(s->manufacturer(), s->model()).trimmed();
    if (desc.isEmpty() || s->model() == name || desc == name) {
        return name;
    }
    return QStringLiteral("%1 (%2)").arg(desc, name);
}

// Small "i" button: shows the explanation as a tooltip (on hover, or on click).
QToolButton *infoButton(const QString &text, QWidget *parent)
{
    auto *b = new QToolButton(parent);
    b->setIcon(QIcon::fromTheme(QStringLiteral("help-contextual"), QIcon::fromTheme(QStringLiteral("dialog-information"))));
    b->setAutoRaise(true);
    b->setFocusPolicy(Qt::NoFocus);
    b->setToolTip(text);
    QObject::connect(b, &QToolButton::clicked, b, [b, text] {
        QToolTip::showText(b->mapToGlobal(QPoint(0, b->height())), text, b);
    });
    return b;
}

QWidget *row(QWidget *main, QToolButton *info, QWidget *parent)
{
    auto *w = new QWidget(parent);
    auto *l = new QHBoxLayout(w);
    l->setContentsMargins(0, 0, 0, 0);
    l->addWidget(main);
    l->addWidget(info);
    l->addStretch();
    return w;
}
} // namespace

// A dropdown whose items have tick boxes; the closed box shows a summary text.
class CheckComboBox : public QComboBox
{
    Q_OBJECT
public:
    explicit CheckComboBox(QWidget *parent = nullptr)
        : QComboBox(parent)
    {
        setModel(&m_model);
        view()->viewport()->installEventFilter(this);
        view()->installEventFilter(this);
        connect(&m_model, &QStandardItemModel::itemChanged, this, [this] {
            update();
            Q_EMIT checkedChanged();
        });
    }

    QStandardItemModel *items() { return &m_model; }

    QString summary() const
    {
        QStringList on;
        for (int i = 0; i < m_model.rowCount(); ++i) {
            if (m_model.item(i)->checkState() == Qt::Checked) {
                on << m_model.item(i)->data(NameRole).toString();
            }
        }
        if (on.isEmpty()) return QStringLiteral("No screens");
        if (on.size() == m_model.rowCount()) return QStringLiteral("All screens");
        return on.join(QStringLiteral(", "));
    }

Q_SIGNALS:
    void checkedChanged();

protected:
    void paintEvent(QPaintEvent *) override
    {
        QStylePainter p(this);
        QStyleOptionComboBox opt;
        initStyleOption(&opt);
        opt.currentText = summary();
        opt.currentIcon = QIcon();
        p.drawComplexControl(QStyle::CC_ComboBox, opt);
        p.drawControl(QStyle::CE_ComboBoxLabel, opt);
    }

    // Toggle items in the open list instead of selecting them (and keep the list open).
    bool eventFilter(QObject *obj, QEvent *ev) override
    {
        if (obj == view()->viewport() && ev->type() == QEvent::MouseButtonRelease) {
            toggle(view()->indexAt(static_cast<QMouseEvent *>(ev)->position().toPoint()));
            return true;
        }
        if (obj == view() && ev->type() == QEvent::KeyPress) {
            const int key = static_cast<QKeyEvent *>(ev)->key();
            if (key == Qt::Key_Space || key == Qt::Key_Return || key == Qt::Key_Enter) {
                toggle(view()->currentIndex());
                return true;
            }
        }
        return QComboBox::eventFilter(obj, ev);
    }

private:
    void toggle(const QModelIndex &idx)
    {
        if (QStandardItem *it = m_model.itemFromIndex(idx)) {
            it->setCheckState(it->checkState() == Qt::Checked ? Qt::Unchecked : Qt::Checked);
        }
    }

    QStandardItemModel m_model;
};

class SnapAssistConfig : public KCModule
{
    Q_OBJECT
public:
    SnapAssistConfig(QObject *parent, const KPluginMetaData &data)
        : KCModule(parent, data)
    {
        auto *form = new QFormLayout(widget());

        m_screens = new CheckComboBox(widget());
        m_screens->setMinimumContentsLength(18);
        form->addRow(QStringLiteral("Show picker on:"),
                     row(m_screens,
                         infoButton(QStringLiteral("Tick the screens where the window picker opens after you snap a window. "
                                                   "Snapping itself works on every screen."),
                                    widget()),
                         widget()));

        m_allScreens = new QCheckBox(QStringLiteral("Include windows from other screens"), widget());
        form->addRow(QStringLiteral("Windows:"),
                     row(m_allScreens,
                         infoButton(QStringLiteral("Also offer windows from your other screens. "
                                                   "A picked window is moved to the screen where you snapped."),
                                    widget()),
                         widget()));

        connect(m_screens, &CheckComboBox::checkedChanged, this, &SnapAssistConfig::markChanged);
        connect(m_allScreens, &QCheckBox::toggled, this, &SnapAssistConfig::markChanged);
    }

    void load() override
    {
        const KConfigGroup g(KSharedConfig::openConfig(QStringLiteral("kwinrc")), kGroup);
        QStringList disabled;
        for (const QString &n : g.readEntry("DisabledScreens", QString()).split(QLatin1Char(','))) {
            if (!n.trimmed().isEmpty()) disabled << n.trimmed();
        }

        QSignalBlocker block(m_screens->items());
        m_screens->items()->clear();
        QStringList matched; // saved entries that belong to a connected screen
        for (const QScreen *s : QGuiApplication::screens()) {
            if (s->name().isEmpty()) continue;   // nothing the script could match it by
            // Same matching as the script: connector name, model, or "manufacturer model"
            // (the simple form lets people type model names like "U2720Q").
            const QStringList names{s->name(), s->model(), QStringLiteral("%1 %2").arg(s->manufacturer(), s->model()).trimmed()};
            QStringList saved;
            for (const QString &entry : disabled) {
                for (const QString &n : names) {
                    if (!n.isEmpty() && entry.compare(n, Qt::CaseInsensitive) == 0 && !saved.contains(entry)) {
                        saved << entry;
                    }
                }
            }
            matched << saved;
            addScreen(s->name(), screenLabel(s), saved.isEmpty(), saved);
        }
        // Keep screens that are switched off but not connected right now, so they can be re-enabled.
        for (const QString &n : disabled) {
            if (!contains(matched, n)) {
                addScreen(n, QStringLiteral("%1 (not connected)").arg(n), false);
            }
        }
        m_screens->update();

        m_allScreens->blockSignals(true);
        m_allScreens->setChecked(g.readEntry("AllScreens", false));
        m_allScreens->blockSignals(false);

        setNeedsSave(false);
        setRepresentsDefaults(isDefault());
    }

    void save() override
    {
        KSharedConfig::Ptr cfg = KSharedConfig::openConfig(QStringLiteral("kwinrc"));
        KConfigGroup g(cfg, kGroup);
        const QStringList disabled = disabledScreens();
        if (disabled.isEmpty()) g.deleteEntry("DisabledScreens");
        else g.writeEntry("DisabledScreens", disabled.join(QStringLiteral(",")));
        if (m_allScreens->isChecked()) g.writeEntry("AllScreens", true);
        else g.deleteEntry("AllScreens");
        cfg->sync();

        // Tell KWin to reread its configuration; the script picks the values up on the next snap.
        QDBusConnection::sessionBus().send(QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.KWin"), QStringLiteral("/KWin"), QStringLiteral("org.kde.KWin"), QStringLiteral("reconfigure")));
        setNeedsSave(false);
    }

    void defaults() override
    {
        for (int i = 0; i < m_screens->items()->rowCount(); ++i) {
            m_screens->items()->item(i)->setCheckState(Qt::Checked);
        }
        m_allScreens->setChecked(false);
        markChanged();
    }

private:
    static bool contains(const QStringList &list, const QString &name)
    {
        return list.contains(name, Qt::CaseInsensitive);
    }

    void addScreen(const QString &name, const QString &label, bool on, const QStringList &saved = {})
    {
        auto *it = new QStandardItem(label);
        it->setData(name, NameRole);
        it->setData(saved, SavedRole);
        it->setFlags(Qt::ItemIsEnabled | Qt::ItemIsUserCheckable);
        it->setCheckState(on ? Qt::Checked : Qt::Unchecked);
        m_screens->items()->appendRow(it);
    }

    QStringList disabledScreens() const
    {
        QStringList off;
        auto *model = m_screens->items();
        for (int i = 0; i < model->rowCount(); ++i) {
            if (model->item(i)->checkState() == Qt::Checked) continue;
            // Keep what was saved (a model name keeps working on any port); only a screen
            // that's newly switched off is written by its connector name.
            const QStringList saved = model->item(i)->data(SavedRole).toStringList();
            off << (saved.isEmpty() ? QStringList{model->item(i)->data(NameRole).toString()} : saved);
        }
        return off;
    }

    bool isDefault() const { return disabledScreens().isEmpty() && !m_allScreens->isChecked(); }

    void markChanged()
    {
        setNeedsSave(true);
        setRepresentsDefaults(isDefault());
    }

    CheckComboBox *m_screens = nullptr;
    QCheckBox *m_allScreens = nullptr;
};

K_PLUGIN_CLASS_WITH_JSON(SnapAssistConfig, "kcm_snapassist.json")

#include "snapassistconfig.moc"
