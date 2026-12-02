// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents3
import org.kde.kirigami as Kirigami

// One virtual machine: state line, quick actions and, when expanded, details.
ColumnLayout {
    id: vmRow

    required property var modelData
    property var conn
    readonly property var vm: modelData
    readonly property bool pending: root.isPending(conn.uri, vm.name)
    readonly property bool canStart: vm.state === "shutoff" || vm.state === "crashed"
    readonly property bool isRunning: vm.state === "running" || vm.state === "blocked"
    readonly property string address: vm.addresses.length > 0 ? vm.addresses[0] : ""
    property bool expanded: false
    property bool confirmForceOff: false

    spacing: 0

    function act(op) {
        confirmForceOff = false;
        root.vmAction(conn.uri, vm.name, op);
    }

    PlasmaComponents3.ItemDelegate {
        Layout.fillWidth: true
        onClicked: vmRow.expanded = !vmRow.expanded

        contentItem: RowLayout {
            spacing: Kirigami.Units.smallSpacing

            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: Kirigami.Units.gridUnit * 0.7
                implicitHeight: implicitWidth
                radius: width / 2
                color: root.severityColor(root.stateSeverity(vmRow.vm))
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    PlasmaComponents3.Label {
                        Layout.fillWidth: true
                        text: vmRow.vm.name
                        textFormat: Text.PlainText
                        font.bold: vmRow.vm.active
                        elide: Text.ElideRight
                    }
                    PlasmaComponents3.Label {
                        visible: vmRow.vm.autostart
                        text: i18nc("starts with the host", "auto")
                        font: Kirigami.Theme.smallFont
                        opacity: 0.6
                        PlasmaComponents3.ToolTip.text: i18n("Starts with the host")
                        PlasmaComponents3.ToolTip.visible: autostartHover.hovered
                        HoverHandler {
                            id: autostartHover
                        }
                    }
                }

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    font: Kirigami.Theme.smallFont
                    opacity: 0.8
                    elide: Text.ElideRight
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    textFormat: Text.PlainText
                    color: root.stateSeverity(vmRow.vm) === "error" || root.stateSeverity(vmRow.vm) === "warning"
                        ? root.severityColor(root.stateSeverity(vmRow.vm)) : Kirigami.Theme.textColor
                    text: {
                        const v = vmRow.vm;
                        const parts = [root.stateText(v)];
                        if (v.active) {
                            if (v.cpuPercent !== null) parts.push(i18n("CPU %1%", v.cpuPercent));
                            parts.push(v.memoryUsedMiB !== null
                                ? i18n("RAM %1 / %2", root.formatMiB(v.memoryUsedMiB), root.formatMiB(v.memoryMiB))
                                : i18n("RAM %1", root.formatMiB(v.memoryMiB)));
                            if (vmRow.address !== "") parts.push(vmRow.address);
                            if (v.uptime !== null) parts.push(i18n("up %1", root.formatAge(v.uptime)));
                        } else {
                            parts.push(i18np("1 vCPU", "%1 vCPUs", v.vcpus), root.formatMiB(v.memoryMiB));
                        }
                        return parts.join("  ·  ");
                    }
                }
            }

            PlasmaComponents3.BusyIndicator {
                visible: vmRow.pending
                running: visible
                implicitWidth: Kirigami.Units.iconSizes.smallMedium
                implicitHeight: implicitWidth
            }

            PlasmaComponents3.ToolButton {
                visible: vmRow.canStart && !vmRow.pending
                icon.name: "media-playback-start"
                onClicked: vmRow.act("start")
                PlasmaComponents3.ToolTip.text: i18n("Start")
                PlasmaComponents3.ToolTip.visible: hovered
                Accessible.name: i18n("Start %1", vmRow.vm.name)
            }

            PlasmaComponents3.ToolButton {
                visible: vmRow.vm.state === "paused" && !vmRow.pending
                icon.name: "media-playback-start"
                onClicked: vmRow.act("resume")
                PlasmaComponents3.ToolTip.text: i18n("Resume")
                PlasmaComponents3.ToolTip.visible: hovered
                Accessible.name: i18n("Resume %1", vmRow.vm.name)
            }

            PlasmaComponents3.ToolButton {
                visible: vmRow.address !== "" && vmRow.isRunning
                icon.name: "utilities-terminal"
                onClicked: root.openSsh(vmRow.conn, vmRow.vm, vmRow.address)
                PlasmaComponents3.ToolTip.text: i18n("SSH to %1", (root.sshUserFor(vmRow.vm) ? root.sshUserFor(vmRow.vm) + "@" : "") + vmRow.address)
                PlasmaComponents3.ToolTip.visible: hovered
                Accessible.name: PlasmaComponents3.ToolTip.text
            }

            PlasmaComponents3.ToolButton {
                visible: vmRow.vm.active && !!(root.tools.virtViewer || root.tools.virtManager)
                icon.name: "video-display"
                onClicked: root.openConsole(vmRow.conn, vmRow.vm)
                PlasmaComponents3.ToolTip.text: i18n("Open console")
                PlasmaComponents3.ToolTip.visible: hovered
                Accessible.name: i18n("Open console of %1", vmRow.vm.name)
            }

            PlasmaComponents3.ToolButton {
                id: menuButton
                icon.name: "overflow-menu"
                onClicked: menu.popup(menuButton, 0, menuButton.height)
                PlasmaComponents3.ToolTip.text: i18n("More actions")
                PlasmaComponents3.ToolTip.visible: hovered
                Accessible.name: i18n("More actions for %1", vmRow.vm.name)
            }
        }
    }

    PlasmaComponents3.Menu {
        id: menu

        PlasmaComponents3.MenuItem {
            text: i18n("Start")
            icon.name: "media-playback-start"
            visible: vmRow.canStart
            height: visible ? implicitHeight : 0
            onTriggered: vmRow.act("start")
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Shut down")
            icon.name: "system-shutdown"
            visible: vmRow.isRunning
            height: visible ? implicitHeight : 0
            onTriggered: vmRow.act("shutdown")
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Reboot")
            icon.name: "system-reboot"
            visible: vmRow.isRunning
            height: visible ? implicitHeight : 0
            onTriggered: vmRow.act("reboot")
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Pause")
            icon.name: "media-playback-pause"
            visible: vmRow.isRunning
            height: visible ? implicitHeight : 0
            onTriggered: vmRow.act("suspend")
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Resume")
            icon.name: "media-playback-start"
            visible: vmRow.vm.state === "paused"
            height: visible ? implicitHeight : 0
            onTriggered: vmRow.act("resume")
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Force off...")
            icon.name: "process-stop"
            visible: vmRow.vm.active
            height: visible ? implicitHeight : 0
            onTriggered: {
                vmRow.expanded = true;
                vmRow.confirmForceOff = true;
            }
        }
        PlasmaComponents3.MenuSeparator {}
        PlasmaComponents3.MenuItem {
            text: i18n("Copy IP address")
            icon.name: "edit-copy"
            visible: vmRow.address !== ""
            height: visible ? implicitHeight : 0
            onTriggered: root.copyText(vmRow.address)
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Start with the host")
            checkable: true
            checked: vmRow.vm.autostart
            onTriggered: vmRow.act(vmRow.vm.autostart ? "autostart-off" : "autostart-on")
        }
    }

    // Force off needs a second click: the guest loses unsaved data.
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit * 1.5
        visible: vmRow.confirmForceOff
        Kirigami.Icon {
            implicitWidth: Kirigami.Units.iconSizes.small
            implicitHeight: implicitWidth
            source: "dialog-warning"
        }
        PlasmaComponents3.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: Kirigami.Theme.smallFont
            text: i18n("Force off %1? Like pulling the power plug: unsaved data in the guest is lost.", vmRow.vm.name)
        }
        PlasmaComponents3.Button {
            text: i18n("Force off")
            icon.name: "process-stop"
            onClicked: vmRow.act("destroy")
        }
        PlasmaComponents3.Button {
            text: i18n("Cancel")
            onClicked: vmRow.confirmForceOff = false
        }
    }

    // Details.
    GridLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit * 1.5
        Layout.bottomMargin: Kirigami.Units.smallSpacing
        visible: vmRow.expanded
        columns: 2
        columnSpacing: Kirigami.Units.largeSpacing
        rowSpacing: 0

        PlasmaComponents3.Label {
            font: Kirigami.Theme.smallFont
            opacity: 0.7
            text: i18n("Resources:")
        }
        PlasmaComponents3.Label {
            Layout.fillWidth: true
            font: Kirigami.Theme.smallFont
            text: i18np("1 vCPU", "%1 vCPUs", vmRow.vm.vcpus) + "  ·  " + root.formatMiB(vmRow.vm.memoryMiB)
        }

        PlasmaComponents3.Label {
            visible: vmRow.vm.disks.length > 0
            font: Kirigami.Theme.smallFont
            opacity: 0.7
            text: i18n("Disks:")
        }
        PlasmaComponents3.Label {
            visible: vmRow.vm.disks.length > 0
            Layout.fillWidth: true
            font: Kirigami.Theme.smallFont
            wrapMode: Text.Wrap
            text: vmRow.vm.disks.map(d => i18n("%1: %2 of %3 used", d.name, root.formatBytes(d.allocation), root.formatBytes(d.capacity))).join("\n")
        }

        PlasmaComponents3.Label {
            visible: vmRow.vm.netRx !== null
            font: Kirigami.Theme.smallFont
            opacity: 0.7
            text: i18n("Network:")
        }
        PlasmaComponents3.Label {
            visible: vmRow.vm.netRx !== null
            Layout.fillWidth: true
            font: Kirigami.Theme.smallFont
            text: i18n("↓ %1/s  ↑ %2/s", root.formatBytes(vmRow.vm.netRx), root.formatBytes(vmRow.vm.netTx))
        }

        PlasmaComponents3.Label {
            visible: vmRow.vm.diskRead !== null
            font: Kirigami.Theme.smallFont
            opacity: 0.7
            text: i18n("Disk I/O:")
        }
        PlasmaComponents3.Label {
            visible: vmRow.vm.diskRead !== null
            Layout.fillWidth: true
            font: Kirigami.Theme.smallFont
            text: i18n("read %1/s  write %2/s", root.formatBytes(vmRow.vm.diskRead), root.formatBytes(vmRow.vm.diskWrite))
        }

        PlasmaComponents3.Label {
            visible: vmRow.vm.addresses.length > 0
            font: Kirigami.Theme.smallFont
            opacity: 0.7
            text: i18n("Addresses:")
        }
        Flow {
            visible: vmRow.vm.addresses.length > 0
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing
            Repeater {
                model: vmRow.vm.addresses
                delegate: PlasmaComponents3.ToolButton {
                    text: modelData
                    icon.name: "edit-copy"
                    font: Kirigami.Theme.smallFont
                    onClicked: root.copyText(modelData)
                    PlasmaComponents3.ToolTip.text: i18n("Copy %1", modelData)
                    PlasmaComponents3.ToolTip.visible: hovered
                }
            }
        }

        PlasmaComponents3.Label {
            visible: vmRow.vm.active && vmRow.vm.addresses.length === 0
            font: Kirigami.Theme.smallFont
            opacity: 0.7
            text: i18n("Addresses:")
        }
        PlasmaComponents3.Label {
            visible: vmRow.vm.active && vmRow.vm.addresses.length === 0
            Layout.fillWidth: true
            font: Kirigami.Theme.smallFont
            wrapMode: Text.Wrap
            opacity: 0.8
            text: i18n("unknown (no DHCP lease from a libvirt network and no guest agent)")
        }
    }
}
