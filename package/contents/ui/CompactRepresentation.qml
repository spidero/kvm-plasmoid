// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami

// Panel / system tray icon with a status badge. The tray forces square icons
// (ContainmentForcesSquarePlasmoids), so never put text next to the icon there.
MouseArea {
    id: compact

    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    onClicked: mouse => {
        if (mouse.button === Qt.MiddleButton) {
            root.refresh();
        } else {
            root.expanded = !root.expanded;
        }
    }

    Kirigami.Icon {
        id: icon
        anchors.fill: parent
        source: Plasmoid.icon
        active: compact.containsMouse
    }

    Rectangle {
        width: Math.max(6, Math.round(icon.width * 0.38))
        height: width
        radius: width / 2
        anchors.right: icon.right
        anchors.bottom: icon.bottom
        color: root.severityColor(root.severity)
        border.color: Kirigami.Theme.backgroundColor
        border.width: Math.max(1, Math.round(width / 6))
        visible: root.status !== null || root.lastError !== ""
    }
}
