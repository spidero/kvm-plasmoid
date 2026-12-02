// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents3
import org.kde.kirigami as Kirigami

// One libvirt connection: a small header (when there are several) and its machines.
ColumnLayout {
    id: section

    required property var modelData
    readonly property var conn: modelData
    property bool showHeader: true

    spacing: 0

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.smallSpacing
        visible: section.showHeader
        Kirigami.Icon {
            implicitWidth: Kirigami.Units.iconSizes.small
            implicitHeight: implicitWidth
            source: section.conn.local ? "computer" : "network-server"
        }
        PlasmaComponents3.Label {
            Layout.fillWidth: true
            text: section.conn.label
            font.bold: true
            elide: Text.ElideRight
            textFormat: Text.PlainText
            PlasmaComponents3.ToolTip.text: section.conn.uri
            PlasmaComponents3.ToolTip.visible: headerHover.hovered
            HoverHandler {
                id: headerHover
            }
        }
    }

    PlasmaComponents3.Label {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        visible: !section.conn.reachable
        wrapMode: Text.Wrap
        font: Kirigami.Theme.smallFont
        color: root.severityColor(section.conn.severity)
        textFormat: Text.PlainText
        text: section.conn.error
    }

    Repeater {
        model: section.conn.domains
        delegate: VmDelegate {
            Layout.fillWidth: true
            conn: section.conn
        }
    }
}
