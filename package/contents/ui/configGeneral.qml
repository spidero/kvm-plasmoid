// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_refreshInterval: refreshInterval.value
    property alias cfg_warnPercent: warnPercent.value

    Kirigami.FormLayout {
        QQC2.SpinBox {
            id: refreshInterval
            Kirigami.FormData.label: i18n("Refresh every (seconds):")
            from: 5
            to: 3600
        }

        QQC2.SpinBox {
            id: warnPercent
            Kirigami.FormData.label: i18n("Warn above (%):")
            from: 1
            to: 100
        }
    }
}
