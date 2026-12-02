// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami

PlasmaExtras.Representation {
    id: full

    Layout.minimumWidth: Kirigami.Units.gridUnit * 18
    Layout.minimumHeight: Kirigami.Units.gridUnit * 12
    Layout.preferredWidth: Kirigami.Units.gridUnit * 22
    Layout.preferredHeight: Kirigami.Units.gridUnit * 20

    collapseMarginsHint: true

    header: PlasmaExtras.PlasmoidHeading {
        contentItem: RowLayout {
            Kirigami.Heading {
                Layout.fillWidth: true
                level: 3
                text: i18n("KVM Virtual Machines")
                elide: Text.ElideRight
            }

            PlasmaComponents3.BusyIndicator {
                implicitWidth: Kirigami.Units.iconSizes.smallMedium
                implicitHeight: implicitWidth
                running: root.busy
                visible: root.busy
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

        PlasmaComponents3.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            contentItem: ListView {
                id: list
                model: root.items
                clip: true
                delegate: PlasmaComponents3.ItemDelegate {
                    required property var modelData
                    width: ListView.view.width
                    contentItem: RowLayout {
                        spacing: Kirigami.Units.smallSpacing
                        Rectangle {
                            implicitWidth: Kirigami.Units.gridUnit * 0.6
                            implicitHeight: implicitWidth
                            radius: width / 2
                            color: root.severityColor(modelData.severity)
                        }
                        PlasmaComponents3.Label {
                            Layout.fillWidth: true
                            text: modelData.name
                            textFormat: Text.PlainText
                            elide: Text.ElideMiddle
                        }
                        PlasmaComponents3.Label {
                            text: i18n("%1%", modelData.percent)
                            color: modelData.severity === "ok" ? Kirigami.Theme.textColor : root.severityColor(modelData.severity)
                        }
                    }
                }

                PlasmaExtras.PlaceholderMessage {
                    anchors.centerIn: parent
                    width: parent.width - Kirigami.Units.gridUnit * 2
                    visible: list.count === 0
                    iconName: root.lastError !== "" ? "data-error" : "dialog-information"
                    text: root.lastError !== "" ? i18n("Cannot read data") : (root.status ? i18n("Nothing to show") : i18n("Loading..."))
                    explanation: root.lastError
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
