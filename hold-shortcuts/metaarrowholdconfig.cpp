// SPDX-License-Identifier: MIT

#include "settings.h"

#include <KCModule>
#include <KConfigGroup>
#include <KPluginFactory>
#include <KSharedConfig>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QFormLayout>
#include <QSpinBox>

class MetaArrowHoldConfig : public KCModule
{
    Q_OBJECT

public:
    MetaArrowHoldConfig(QObject *parent, const KPluginMetaData &data)
        : KCModule(parent, data)
        , m_config(KSharedConfig::openConfig(QStringLiteral("kwinrc")), MetaArrowHold::configGroup)
        , m_delay(new QSpinBox(widget()))
    {
        m_delay->setRange(MetaArrowHold::minimumDelay, MetaArrowHold::maximumDelay);
        m_delay->setSingleStep(25);
        m_delay->setSuffix(tr(" ms"));
        m_delay->setToolTip(tr("Release sooner to use Meta+Up or Meta+Down. Hold for this long to use Meta+Page Up or Meta+Page Down."));
        auto *form = new QFormLayout(widget());
        form->addRow(tr("Hold delay"), m_delay);
        connect(m_delay, &QSpinBox::valueChanged, this, &MetaArrowHoldConfig::updateState);
    }

    void load() override
    {
        m_config.config()->reparseConfiguration();
        m_savedDelay = MetaArrowHold::clampDelay(m_config.readEntry(MetaArrowHold::delayKey, MetaArrowHold::defaultDelay));
        m_delay->setValue(m_savedDelay);
        updateState();
    }

    void save() override
    {
        m_savedDelay = m_delay->value();
        if (m_savedDelay == MetaArrowHold::defaultDelay) {
            m_config.deleteEntry(MetaArrowHold::delayKey);
        } else {
            m_config.writeEntry(MetaArrowHold::delayKey, m_savedDelay);
        }
        m_config.sync();

        auto notify = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/Effects"),
                                                     QStringLiteral("org.kde.kwin.Effects"), QStringLiteral("reconfigureEffect"));
        notify << QStringLiteral("metaarrowhold");
        QDBusConnection::sessionBus().send(notify);
        updateState();
    }

    void defaults() override
    {
        m_delay->setValue(MetaArrowHold::defaultDelay);
        updateState();
    }

private:
    void updateState()
    {
        setNeedsSave(m_delay->value() != m_savedDelay);
        setRepresentsDefaults(m_delay->value() == MetaArrowHold::defaultDelay);
    }

    KConfigGroup m_config;
    QSpinBox *m_delay;
    int m_savedDelay = MetaArrowHold::defaultDelay;
};

K_PLUGIN_CLASS(MetaArrowHoldConfig)

#include "metaarrowholdconfig.moc"
