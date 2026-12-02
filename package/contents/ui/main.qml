// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    // Last document from the helper (contents/code/helper.py), null before the first run.
    property var status: null
    property string lastError: ""
    property bool busy: false
    // A refresh asked for while another one runs is queued, not dropped.
    property bool refreshPending: false
    property date lastUpdate
    property var callbacks: ({})
    property int runCounter: 0

    readonly property string helperPath: decodeURIComponent(Qt.resolvedUrl("../code/helper.py").toString().replace(/^file:\/\//, ""))
    readonly property var cfg: Plasmoid.configuration
    readonly property var items: status && status.items ? status.items : []
    readonly property string severity: lastError !== "" || (status && status.error) ? "error" : (status ? status.severity : "unknown")

    Plasmoid.icon: Qt.resolvedUrl("../icons/widget.svg")
    Plasmoid.status: severity === "error" || severity === "warning" ? PlasmaCore.Types.NeedsAttentionStatus : PlasmaCore.Types.ActiveStatus

    toolTipMainText: i18n("KVM Virtual Machines")
    toolTipSubText: summaryText()

    compactRepresentation: CompactRepresentation {}
    fullRepresentation: FullRepresentation {}

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Refresh")
            icon.name: "view-refresh"
            onTriggered: root.refresh()
        }
    ]

    function severityColor(sev) {
        switch (sev) {
        case "ok": return Kirigami.Theme.positiveTextColor;
        case "warning": return Kirigami.Theme.neutralTextColor;
        case "error": return Kirigami.Theme.negativeTextColor;
        default: return Kirigami.Theme.disabledTextColor;
        }
    }

    function summaryText() {
        if (lastError !== "") return lastError;
        if (!status) return i18n("Loading...");
        if (status.error) return status.error;
        const bad = items.filter(i => i.severity !== "ok").length;
        return bad > 0 ? i18np("1 item needs attention", "%1 items need attention", bad) : i18n("Everything is fine");
    }

    // Single-quote a string for /bin/sh.
    function shq(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'";
    }

    function helperCommand(args) {
        return "python3 " + shq(helperPath) + " " + args.map(shq).join(" ");
    }

    function run(cmd, callback) {
        // The executable engine keys sources by command line; a counter keeps them unique.
        const source = cmd + " #" + (++runCounter);
        callbacks[source] = callback;
        executable.connectSource(source);
    }

    function refresh() {
        if (busy) {
            refreshPending = true;
            return;
        }
        busy = true;
        refreshPending = false;
        const args = ["status", "--warn-percent", String(Math.max(1, cfg.warnPercent))];
        run(helperCommand(args), (code, stdout, stderr) => {
            busy = false;
            lastUpdate = new Date();
            if (refreshPending) {
                Qt.callLater(refresh);
            }
            try {
                status = JSON.parse(stdout);
                lastError = "";
            } catch (e) {
                lastError = stderr.trim() !== "" ? stderr.trim().split("\n").pop() : i18n("Helper failed (exit code %1)", code);
            }
        });
    }

    P5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            const cb = root.callbacks[source];
            delete root.callbacks[source];
            if (cb) {
                cb(data["exit code"], data["stdout"] || "", data["stderr"] || "");
            }
        }
    }

    Timer {
        id: refreshTimer
        interval: Math.max(5, root.cfg.refreshInterval) * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    onExpandedChanged: if (root.expanded) refresh()

    Connections {
        target: Plasmoid.configuration
        function onValueChanged() {
            refreshTimer.restart();
            root.refresh();
        }
    }
}
