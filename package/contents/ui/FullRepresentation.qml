// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami

PlasmaExtras.Representation {
    id: full

    Layout.minimumWidth: Kirigami.Units.gridUnit * 22
    Layout.minimumHeight: Kirigami.Units.gridUnit * 14
    Layout.preferredWidth: Kirigami.Units.gridUnit * 28
    Layout.preferredHeight: Kirigami.Units.gridUnit * 26

    collapseMarginsHint: true

    header: PlasmaExtras.PlasmoidHeading {
        contentItem: RowLayout {
            spacing: Kirigami.Units.smallSpacing

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Kirigami.Heading {
                    Layout.fillWidth: true
                    level: 3
                    text: i18n("Virtual machines")
                    elide: Text.ElideRight
                }
                PlasmaComponents3.Label {
                    visible: root.status !== null && root.status.total > 0
                    font: Kirigami.Theme.smallFont
                    opacity: 0.8
                    text: root.status ? i18n("%1 of %2 running", root.status.running, root.status.total) : ""
                }
            }

            PlasmaComponents3.BusyIndicator {
                implicitWidth: Kirigami.Units.iconSizes.smallMedium
                implicitHeight: implicitWidth
                running: root.busy
                visible: root.busy
            }

            PlasmaComponents3.ToolButton {
                visible: !!(root.tools.karton || root.tools.virtManager)
                icon.name: root.tools.karton ? "karton" : "virt-manager"
                onClicked: root.openManager()
                PlasmaComponents3.ToolTip.text: root.tools.karton ? i18n("Open Karton") : i18n("Open Virtual Machine Manager")
                PlasmaComponents3.ToolTip.visible: hovered
                Accessible.name: PlasmaComponents3.ToolTip.text
            }

            PlasmaComponents3.ToolButton {
                icon.name: "view-refresh"
                enabled: !root.busy
                onClicked: root.refresh()
                PlasmaComponents3.ToolTip.text: i18n("Refresh")
                PlasmaComponents3.ToolTip.visible: hovered
                Accessible.name: i18n("Refresh")
            }

            PlasmaComponents3.ToolButton {
                icon.name: "configure"
                onClicked: Plasmoid.internalAction("configure").trigger()
                PlasmaComponents3.ToolTip.text: i18n("Configure...")
                PlasmaComponents3.ToolTip.visible: hovered
                Accessible.name: i18n("Configure...")
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Kirigami.Units.smallSpacing

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            type: Kirigami.MessageType.Error
            text: root.actionError
            visible: root.actionError !== ""
            showCloseButton: true
            onVisibleChanged: if (!visible) root.actionError = ""
        }

        PlasmaComponents3.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            contentItem: ListView {
                id: list
                model: root.connections
                spacing: Kirigami.Units.largeSpacing
                clip: true
                reuseItems: false
                delegate: ConnectionSection {
                    width: list.width
                    showHeader: root.connections.length > 1 || !modelData.local
                }

                PlasmaExtras.PlaceholderMessage {
                    anchors.centerIn: parent
                    width: parent.width - Kirigami.Units.gridUnit * 2
                    visible: list.count === 0 || (root.status !== null && root.status.total === 0 && root.connections.every(c => c.reachable))
                    iconName: root.lastError !== "" ? "data-error" : "computer"
                    text: {
                        if (root.lastError !== "") return i18n("Cannot read virtual machines");
                        if (!root.status) return i18n("Loading...");
                        return i18n("No virtual machines");
                    }
                    explanation: root.lastError !== "" ? root.lastError
                        : (root.status ? i18n("Create one in Virtual Machine Manager, or add more connections in the settings.") : "")
                }
            }
        }

        PlasmaComponents3.Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
            font: Kirigami.Theme.smallFont
            opacity: 0.7
            visible: root.status !== null
            text: i18n("Updated %1", Qt.formatTime(root.lastUpdate, Qt.locale().timeFormat(Locale.ShortFormat)))
        }
    }
}
