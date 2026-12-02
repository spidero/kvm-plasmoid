// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.notification
import org.kde.kquickcontrolsaddons as KQuickControlsAddons

PlasmoidItem {
    id: root

    // Last document from the helper (contents/code/kvm_status.py), null before the first run.
    property var status: null
    property string lastError: ""
    // Error of the last start/stop/... action, shown until dismissed or the next action.
    property string actionError: ""
    property bool busy: false
    // A refresh asked for while another one runs is queued, not dropped.
    property bool refreshPending: false
    // "uri|name" of machines with an action in flight.
    property var pendingActions: ({})
    property date lastUpdate
    property var callbacks: ({})
    property int runCounter: 0

    readonly property string helperPath: decodeURIComponent(Qt.resolvedUrl("../code/kvm_status.py").toString().replace(/^file:\/\//, ""))
    readonly property var cfg: Plasmoid.configuration
    readonly property var connections: status && status.connections ? status.connections : []
    readonly property var tools: status && status.tools ? status.tools : ({})
    readonly property string severity: lastError !== "" || (status && status.error) ? "error" : (status ? status.severity : "unknown")

    Plasmoid.icon: Qt.resolvedUrl("../icons/kvm-machines.svg")
    Plasmoid.status: severity === "error" || severity === "warning" ? PlasmaCore.Types.NeedsAttentionStatus : PlasmaCore.Types.ActiveStatus

    toolTipMainText: i18n("Virtual machines")
    toolTipSubText: summaryText()

    compactRepresentation: CompactRepresentation {}
    fullRepresentation: FullRepresentation {}

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Refresh")
            icon.name: "view-refresh"
            onTriggered: root.refresh()
        },
        PlasmaCore.Action {
            text: i18n("Open Virtual Machine Manager")
            icon.name: "virt-manager"
            visible: root.tools.virtManager !== undefined && root.tools.virtManager !== ""
            onTriggered: root.openManager()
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

    function stateSeverity(vm) {
        if (vm.state === "crashed" || vm.reason) return "error";
        if (vm.state === "paused") return "warning";
        if (vm.active) return "ok";
        return "idle";
    }

    function stateText(vm) {
        switch (vm.state) {
        case "running": return i18n("running");
        case "blocked": return i18n("blocked");
        case "paused":
            if (vm.reason === "ioerror") return i18n("paused: I/O error");
            if (vm.reason === "watchdog") return i18n("paused: watchdog");
            if (vm.reason !== "") return i18n("paused: error");
            return i18n("paused");
        case "shutdown": return i18n("shutting down");
        case "shutoff": return i18n("shut off");
        case "crashed": return i18n("crashed");
        case "pmsuspended": return i18n("suspended");
        default: return vm.state;
        }
    }

    function summaryText() {
        if (lastError !== "") return lastError;
        if (!status) return i18n("Loading...");
        if (status.error) return status.error;
        const lines = [];
        if (status.total === 0) {
            lines.push(i18n("No virtual machines"));
        } else {
            lines.push(i18n("%1 of %2 running", status.running, status.total));
        }
        connections.forEach(c => {
            if (!c.reachable) lines.push(i18n("%1: unreachable", c.label));
            c.domains.forEach(d => {
                if (stateSeverity(d) === "error" || stateSeverity(d) === "warning") {
                    lines.push(d.name + ": " + stateText(d));
                }
            });
        });
        return lines.join("\n");
    }

    function formatAge(seconds) {
        if (seconds === null || seconds === undefined) return "";
        if (seconds < 60) return i18nc("age in seconds", "%1s", seconds);
        if (seconds < 3600) return i18nc("age in minutes", "%1m", Math.floor(seconds / 60));
        if (seconds < 86400) return i18nc("age in hours", "%1h", Math.floor(seconds / 3600));
        return i18nc("age in days", "%1d", Math.floor(seconds / 86400));
    }

    function formatBytes(n) {
        if (n === null || n === undefined) return "";
        const units = ["B", "KiB", "MiB", "GiB", "TiB"];
        let i = 0;
        while (n >= 1024 && i < units.length - 1) {
            n /= 1024;
            i++;
        }
        return (i === 0 || n >= 100 ? Math.round(n) : n.toFixed(1)) + " " + units[i];
    }

    function formatMiB(mib) {
        return mib >= 1024 ? (mib / 1024).toFixed(mib % 1024 === 0 ? 0 : 1) + " GiB" : mib + " MiB";
    }

    // "machine=user" pairs, one per line or comma-separated.
    readonly property var sshUsers: {
        const map = {};
        String(cfg.sshUsers || "").split(/[\n,]/).forEach(line => {
            const i = line.indexOf("=");
            if (i > 0) {
                map[line.slice(0, i).trim()] = line.slice(i + 1).trim();
            }
        });
        return map;
    }

    // Single-quote a string for /bin/sh.
    function shq(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'";
    }

    function helperCommand(args) {
        return "python3 " + shq(helperPath) + " --virsh " + shq(cfg.virshPath || "virsh")
            + " --timeout " + Math.max(1, cfg.requestTimeout)
            + " --instance " + shq(String(Plasmoid.id)) + " " + args.map(shq).join(" ");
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
        const args = ["status", "--uris", String(cfg.connections || "qemu:///system")];
        if (cfg.unreachableIsError) args.push("--unreachable-is-error");
        if (cfg.notifyStarts) args.push("--notify-starts");
        run(helperCommand(args), (code, stdout, stderr) => {
            busy = false;
            lastUpdate = new Date();
            if (refreshPending) {
                Qt.callLater(refresh);
            }
            try {
                status = JSON.parse(stdout);
                lastError = "";
                if (cfg.notificationsEnabled) {
                    (status.notifications || []).forEach(n => notify(n));
                }
            } catch (e) {
                lastError = stderr.trim() !== "" ? stderr.trim().split("\n").pop() : i18n("Helper failed (exit code %1)", code);
            }
        });
    }

    function isPending(uri, name) {
        return pendingActions[uri + "|" + name] === true;
    }

    function vmAction(uri, name, op) {
        const key = uri + "|" + name;
        const p = Object.assign({}, pendingActions);
        p[key] = true;
        pendingActions = p;
        actionError = "";
        run(helperCommand(["action", uri, name, op]), (code, stdout, stderr) => {
            const q = Object.assign({}, pendingActions);
            delete q[key];
            pendingActions = q;
            try {
                const res = JSON.parse(stdout);
                actionError = res.ok ? "" : i18n("%1: %2", name, res.error);
            } catch (e) {
                actionError = stderr.trim() || i18n("Helper failed (exit code %1)", code);
            }
            refresh();
            // A shutdown or start takes a few seconds; look again soon instead of waiting a full interval.
            followUp.count = 4;
            followUp.restart();
        });
    }

    // Launch a GUI program, detached from plasmashell.
    function launch(shellCmd) {
        run("setsid -f " + shellCmd + " >/dev/null 2>&1", () => {});
    }

    // Run a shell command in a terminal window that stays open afterwards.
    function openInTerminal(shellCmd) {
        const inner = shellCmd + "; exec \"${SHELL:-bash}\"";
        launch((cfg.terminalCommand || "konsole -e") + " bash -c " + shq(inner));
    }

    function openConsole(conn, vm) {
        if (tools.virtViewer) {
            launch(shq(tools.virtViewer) + " --connect " + shq(conn.uri) + " --wait " + shq(vm.name));
        } else if (tools.virtManager) {
            launch(shq(tools.virtManager) + " --connect " + shq(conn.uri) + " --show-domain-console " + shq(vm.name));
        }
    }

    function sshUserFor(vm) {
        return sshUsers[vm.name] || cfg.sshUser || "";
    }

    function openSsh(conn, vm, address) {
        const user = sshUserFor(vm);
        let cmd = "ssh";
        if (conn.sshJump) {
            cmd += " -J " + shq(conn.sshJump);
        }
        cmd += " " + shq((user ? user + "@" : "") + address);
        openInTerminal(cmd);
    }

    function openManager() {
        if (tools.karton) {
            launch(shq(tools.karton));
        } else if (tools.virtManager) {
            launch(shq(tools.virtManager));
        }
    }

    function copyText(text) {
        clipboard.content = text;
    }

    function notify(n) {
        let title, icon = "dialog-information";
        let urgency = Notification.NormalUrgency;
        switch (n.kind) {
        case "crashed":
            title = i18n("%1 crashed", n.domain);
            icon = "dialog-error";
            urgency = Notification.HighUrgency;
            break;
        case "paused":
            title = n.reason ? i18n("%1 was paused because of an error", n.domain) : i18n("%1 was paused", n.domain);
            icon = n.reason ? "dialog-error" : "media-playback-pause";
            urgency = n.reason ? Notification.HighUrgency : Notification.NormalUrgency;
            break;
        case "stopped":
            title = i18n("%1 stopped", n.domain);
            icon = "system-shutdown";
            break;
        default:
            title = i18n("%1 started", n.domain);
            icon = "media-playback-start";
            urgency = Notification.LowUrgency;
        }
        const note = notificationComponent.createObject(root, {
            title: title,
            text: i18n("Connection: %1", n.connection),
            iconName: icon,
            urgency: urgency
        });
        note.sendEvent();
    }

    KQuickControlsAddons.Clipboard {
        id: clipboard
    }

    Component {
        id: notificationComponent
        Notification {
            componentName: "plasma_workspace"
            eventId: "notification"
            autoDelete: true
        }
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

    // A few quick refreshes after an action.
    Timer {
        id: followUp
        property int count: 0
        interval: 3000
        repeat: true
        onTriggered: {
            root.refresh();
            if (--count <= 0) stop();
        }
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
