// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_connections: connections.text
    property alias cfg_refreshInterval: refreshInterval.value
    property alias cfg_unreachableIsError: unreachableIsError.checked
    property alias cfg_sshUser: sshUser.text
    property alias cfg_sshUsers: sshUsers.text
    property alias cfg_terminalCommand: terminalCommand.text
    property alias cfg_virshPath: virshPath.text
    property alias cfg_requestTimeout: requestTimeout.value

    Kirigami.FormLayout {
        QQC2.TextArea {
            id: connections
            Kirigami.FormData.label: i18n("Connections:")
            Layout.preferredWidth: Kirigami.Units.gridUnit * 18
            Layout.preferredHeight: Kirigami.Units.gridUnit * 4
            placeholderText: "qemu:///system"
        }
        QQC2.Label {
            Layout.maximumWidth: Kirigami.Units.gridUnit * 18
            wrapMode: Text.Wrap
            font: Kirigami.Theme.smallFont
            text: i18n("One libvirt URI per line, e.g. qemu:///system, qemu:///session or qemu+ssh://user@server/system. Remote hosts need SSH key login (no password prompt).")
        }

        QQC2.SpinBox {
            id: refreshInterval
            Kirigami.FormData.label: i18n("Refresh every (seconds):")
            from: 5
            to: 3600
        }

        QQC2.CheckBox {
            id: unreachableIsError
            text: i18n("Treat unreachable connections as errors")
        }

        Item {
            Kirigami.FormData.isSection: true
        }

        QQC2.TextField {
            id: sshUser
            Kirigami.FormData.label: i18n("SSH user:")
            placeholderText: i18n("from ~/.ssh/config")
        }

        QQC2.TextArea {
            id: sshUsers
            Kirigami.FormData.label: i18n("SSH user per machine:")
            Layout.preferredWidth: Kirigami.Units.gridUnit * 18
            Layout.preferredHeight: Kirigami.Units.gridUnit * 4
            placeholderText: i18n("one per line, e.g.\nweb-01=admin\nwin11=piotr")
        }

        QQC2.TextField {
            id: terminalCommand
            Kirigami.FormData.label: i18n("Terminal command:")
            QQC2.ToolTip.text: i18n("Command that runs a program in a terminal, e.g. \"konsole -e\", \"kitty\" or \"alacritty -e\".")
            QQC2.ToolTip.visible: hovered
        }

        Item {
            Kirigami.FormData.isSection: true
        }

        QQC2.TextField {
            id: virshPath
            Kirigami.FormData.label: i18n("virsh:")
        }

        QQC2.SpinBox {
            id: requestTimeout
            Kirigami.FormData.label: i18n("Timeout (seconds):")
            from: 1
            to: 120
        }
    }
}
