// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_notificationsEnabled: notifyEnabled.checked
    property alias cfg_notifyStarts: notifyStarts.checked

    Kirigami.FormLayout {
        QQC2.CheckBox {
            id: notifyEnabled
            Kirigami.FormData.label: i18n("Notifications:")
            text: i18n("When a machine stops, crashes or is paused")
        }
        QQC2.CheckBox {
            id: notifyStarts
            enabled: notifyEnabled.checked
            text: i18n("Also when a machine starts")
        }
        QQC2.Label {
            Layout.maximumWidth: Kirigami.Units.gridUnit * 22
            wrapMode: Text.Wrap
            font: Kirigami.Theme.smallFont
            text: i18n("Changes you make from the widget itself (start, shut down, pause...) are not notified.")
        }
    }
}
