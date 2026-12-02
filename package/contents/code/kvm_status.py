#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Backend helper for the KVM Virtual Machines plasmoid.

Runs virsh (so every libvirt connection URI keeps working, local or qemu+ssh://)
and prints a compact JSON document the QML side can render directly.

Commands:
  status   state, addresses and usage of all domains of the given connections
  action   start / shutdown / reboot / suspend / resume / destroy / autostart a domain
"""

import argparse
import concurrent.futures
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.parse

SCHEMA_VERSION = 1

# virDomainState
STATES = {0: "nostate", 1: "running", 2: "blocked", 3: "paused", 4: "shutdown", 5: "shutoff",
          6: "crashed", 7: "pmsuspended"}
# Domains that use the host (CPU, memory, network).
ACTIVE_STATES = {"running", "blocked", "paused", "shutdown", "pmsuspended"}
SEVERITY_ORDER = {"ok": 0, "offline": 1, "warning": 2, "error": 3}
# virDomainPausedReason values that mean trouble (libvirt pauses a guest e.g. when the host disk is full).
BAD_PAUSE_REASONS = {5: "ioerror", 6: "watchdog", 10: "crashed", 13: "postcopy-failed", 14: "api-error"}

ACTIONS = {
    "start": ["start"],
    "shutdown": ["shutdown"],
    "reboot": ["reboot"],
    "suspend": ["suspend"],
    "resume": ["resume"],
    "destroy": ["destroy"],
    "autostart-on": ["autostart"],
    "autostart-off": ["autostart", "--disable"],
}
# State an action is expected to lead to; such transitions are not notified.
EXPECTED = {"start": "running", "shutdown": "shutoff", "destroy": "shutoff", "suspend": "paused",
            "resume": "running", "reboot": "running"}
EXPECT_WINDOW = 300  # seconds

EXTRA_PATH_DIRS = ["~/.local/bin", "~/bin", "/usr/local/bin", "/usr/sbin", "/snap/bin",
                   "/home/linuxbrew/.linuxbrew/bin"]


class VirshError(Exception):
    pass


def extend_path():
    parts = os.environ.get("PATH", "").split(os.pathsep)
    for d in EXTRA_PATH_DIRS:
        d = os.path.expanduser(d)
        if d not in parts and os.path.isdir(d):
            parts.append(d)
    os.environ["PATH"] = os.pathsep.join(p for p in parts if p)


def find_tool(name):
    return shutil.which(os.path.expanduser(name)) or ""


def no_prompt_uri(uri):
    """For ssh transports never ask for a password (plasmashell has no terminal)."""
    u = urllib.parse.urlsplit(uri)
    if "+ssh" not in u.scheme:
        return uri
    query = urllib.parse.parse_qs(u.query)
    if "no_tty" in query:
        return uri
    return urllib.parse.urlunsplit(u._replace(query=(u.query + "&" if u.query else "") + "no_tty=1"))


def run_virsh(uri, args, virsh="virsh", timeout=10):
    cmd = [virsh, "-q", "-c", no_prompt_uri(uri)] + args
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
    except FileNotFoundError:
        raise VirshError("virsh not found in PATH (install libvirt-clients)")
    except subprocess.TimeoutExpired:
        raise VirshError("timed out after %ds" % timeout)
    if proc.returncode != 0:
        raise VirshError(short_error(proc.stderr) or "virsh exited with code %d" % proc.returncode)
    return proc.stdout


def short_error(stderr):
    lines = [l.strip() for l in (stderr or "").splitlines() if l.strip()]
    for line in lines:
        if line.startswith("error:"):
            rest = [l for l in lines if l.startswith("error:")]
            msg = rest[-1][len("error:"):].strip()
            return msg[:300]
    return lines[-1][:300] if lines else ""


def is_local(uri):
    u = urllib.parse.urlsplit(uri)
    return u.netloc == "" and "+" not in u.scheme


def ssh_jump(uri):
    """user@host[:port] to reach guests of a qemu+ssh:// connection, or ''."""
    u = urllib.parse.urlsplit(uri)
    if "+ssh" not in u.scheme or not u.hostname:
        return ""
    jump = (u.username + "@" if u.username else "") + u.hostname
    return jump + (":%d" % u.port if u.port else "")


def connection_label(uri):
    u = urllib.parse.urlsplit(uri)
    path = u.path.strip("/") or "system"
    host = u.hostname or "localhost"
    return "%s (%s)" % (host, path) if host != "localhost" else path


# ---------------------------------------------------------------------------
# Parsing (pure functions, unit tested)
# ---------------------------------------------------------------------------

def parse_domstats(text):
    """virsh domstats --raw -> {name: {key: value}} (numbers converted)."""
    domains, cur = {}, None
    for line in text.splitlines():
        line = line.strip()
        m = re.match(r"^Domain: '(.*)'$", line)
        if m:
            cur = domains.setdefault(m.group(1), {})
            continue
        if cur is None or "=" not in line:
            continue
        key, value = line.split("=", 1)
        try:
            cur[key] = int(value)
        except ValueError:
            try:
                cur[key] = float(value)
            except ValueError:
                cur[key] = value
    return domains


def parse_domifaddr(text):
    """Addresses from virsh domifaddr output, IPv4 first, link-local IPv6 dropped."""
    v4, v6 = [], []
    for line in text.splitlines():
        fields = line.split()
        for i, f in enumerate(fields):
            if f in ("ipv4", "ipv6") and i + 1 < len(fields):
                addr = fields[i + 1].split("/")[0]
                if f == "ipv4" and not addr.startswith("127."):
                    v4.append(addr)
                elif f == "ipv6" and not addr.lower().startswith("fe80") and addr != "::1":
                    v6.append(addr)
    out = []
    for a in v4 + v6:
        if a not in out:
            out.append(a)
    return out


def parse_etimes(text):
    """`ps -o etimes=,args=` -> {guest name: seconds running} for QEMU processes."""
    out = {}
    for line in text.splitlines():
        parts = line.strip().split(None, 1)
        if len(parts) != 2 or not parts[0].isdigit():
            continue
        m = re.search(r"-name\s+(?:guest=)?((?:[^,\s]|,,)+)", parts[1])
        if m:
            out[m.group(1).replace(",,", ",")] = int(parts[0])
    return out


def domain_info(name, stats, autostart, prev, now):
    """One domain for the UI. prev: last sample {"t", "cpu", "rx", "tx", "rd", "wr"} or None.

    Returns (info, sample) where sample is stored for the next run.
    """
    state = STATES.get(stats.get("state.state"), "nostate")
    vcpus = stats.get("vcpu.current") or stats.get("vcpu.maximum") or 0
    mem_max = stats.get("balloon.maximum") or stats.get("balloon.current") or 0  # KiB
    info = {
        "name": name,
        "state": state,
        "reason": BAD_PAUSE_REASONS.get(stats.get("state.reason"), "") if state == "paused" else "",
        "active": state in ACTIVE_STATES,
        "autostart": name in autostart,
        "vcpus": vcpus,
        "memoryMiB": round(mem_max / 1024),
        "memoryUsedMiB": None,
        "cpuPercent": None,
        "netRx": None, "netTx": None,   # bytes per second
        "diskRead": None, "diskWrite": None,
        "disks": [],
        "addresses": [],
        "uptime": None,
    }
    for i in range(stats.get("block.count", 0)):
        p = "block.%d." % i
        cap = stats.get(p + "capacity")
        path = stats.get(p + "path", "")
        if cap and not str(path).lower().endswith(".iso"):
            info["disks"].append({"name": stats.get(p + "name", "?"), "capacity": cap,
                                  "allocation": stats.get(p + "allocation") or stats.get(p + "physical") or 0})

    if not info["active"]:
        return info, None

    # Guest memory in use: needs the balloon driver statistics, else the QEMU process RSS.
    avail, unused = stats.get("balloon.available"), stats.get("balloon.unused")
    if avail and unused is not None:
        info["memoryUsedMiB"] = round((avail - unused) / 1024)
    elif stats.get("balloon.rss"):
        info["memoryUsedMiB"] = round(min(stats["balloon.rss"], mem_max or stats["balloon.rss"]) / 1024)

    sample = {"t": now, "cpu": stats.get("cpu.time"),
              "rx": sum(stats.get("net.%d.rx.bytes" % i, 0) for i in range(stats.get("net.count", 0))),
              "tx": sum(stats.get("net.%d.tx.bytes" % i, 0) for i in range(stats.get("net.count", 0))),
              "rd": sum(stats.get("block.%d.rd.bytes" % i, 0) for i in range(stats.get("block.count", 0))),
              "wr": sum(stats.get("block.%d.wr.bytes" % i, 0) for i in range(stats.get("block.count", 0)))}
    if prev and prev.get("t") and now > prev["t"]:
        dt = now - prev["t"]
        if sample["cpu"] is not None and prev.get("cpu") is not None and sample["cpu"] >= prev["cpu"]:
            # cpu.time is in nanoseconds, summed over all vCPUs.
            info["cpuPercent"] = min(100, round((sample["cpu"] - prev["cpu"]) / (dt * 1e9 * max(1, vcpus)) * 100))
        for key, field in (("rx", "netRx"), ("tx", "netTx"), ("rd", "diskRead"), ("wr", "diskWrite")):
            if prev.get(key) is not None and sample[key] >= prev[key]:
                info[field] = round((sample[key] - prev[key]) / dt)
    return info, sample


def domain_severity(d):
    if d["state"] == "crashed" or d.get("reason"):
        return "error"
    if d["state"] == "paused":
        return "warning"
    return "ok"


def connection_severity(conn, unreachable_is_error=False):
    if not conn["reachable"]:
        return "error" if unreachable_is_error else "offline"
    sev = "ok"
    for d in conn["domains"]:
        sev = max(sev, domain_severity(d), key=SEVERITY_ORDER.get)
    return sev


def overall(connections):
    """Panel badge: worst problem; 'ok' with something running, 'idle' when all is shut off."""
    sev = "ok"
    for c in connections:
        if c["reachable"]:
            sev = max(sev, c["severity"], key=SEVERITY_ORDER.get)
    if sev != "ok":
        return sev
    if not any(c["reachable"] for c in connections) and connections:
        return "offline"
    running = sum(1 for c in connections for d in c.get("domains", []) if d["active"])
    return "ok" if running else "idle"


# ---------------------------------------------------------------------------
# Notifications (diff against the previous run)
# ---------------------------------------------------------------------------

def compute_notifications(connections, state, now, expected, notify_starts=False):
    """[(notification)], new_state. Transitions caused by the widget's own actions are skipped."""
    out, new_state = [], {}
    for c in connections:
        uri = c["uri"]
        prev = state.get(uri)
        if not c["reachable"]:
            new_state[uri] = prev or {}
            continue
        cur = {d["name"]: d["state"] for d in c["domains"]}
        new_state[uri] = cur
        if prev is None:
            continue  # first run: baseline only
        for name, st in cur.items():
            old = prev.get(name)
            if old is None or old == st:
                continue
            exp = expected.get("%s|%s" % (uri, name))
            if exp and exp.get("state") == st and now - exp.get("t", 0) < EXPECT_WINDOW:
                continue
            if st == "crashed":
                kind, sev = "crashed", "error"
            elif st == "shutoff":
                kind, sev = "stopped", "warning"
            elif st == "paused":
                kind, sev = ("paused", "error") if d_reason(c, name) else ("paused", "warning")
            elif st == "running" and old in ("shutoff", "crashed"):
                if not notify_starts:
                    continue
                kind, sev = "started", "ok"
            else:
                continue
            out.append({"connection": c["label"], "uri": uri, "domain": name, "kind": kind, "severity": sev,
                        "reason": d_reason(c, name)})
    return out, new_state


def d_reason(conn, name):
    for d in conn["domains"]:
        if d["name"] == name:
            return d.get("reason", "")
    return ""


def state_path(instance):
    base = os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")
    safe = re.sub(r"[^A-Za-z0-9_.-]", "_", str(instance))
    return os.path.join(base, "kvm-plasmoid", "state-%s.json" % safe)


def load_state(path):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def save_state(path, state):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state, f)
    os.replace(tmp, path)


# ---------------------------------------------------------------------------
# Collection
# ---------------------------------------------------------------------------

def addresses(uri, name, opts):
    """Guest IPs: DHCP leases of libvirt networks, then the guest agent, then the ARP table."""
    for source in ("lease", "agent", "arp"):
        try:
            found = parse_domifaddr(run_virsh(uri, ["domifaddr", name, "--source", source], opts.virsh, opts.timeout))
        except VirshError:
            continue
        if found:
            return found
    return []


def check_connection(uri, opts, now, samples, etimes):
    conn = {"uri": uri, "label": connection_label(uri), "local": is_local(uri), "sshJump": ssh_jump(uri),
            "reachable": False, "error": "", "domains": []}
    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            f_stats = pool.submit(run_virsh, uri, ["domstats", "--raw"], opts.virsh, opts.timeout)
            f_auto = pool.submit(run_virsh, uri, ["list", "--all", "--autostart", "--name"], opts.virsh, opts.timeout)
            stats = parse_domstats(f_stats.result())
            try:
                autostart = set(l.strip() for l in f_auto.result().splitlines() if l.strip())
            except VirshError:
                autostart = set()
        conn["reachable"] = True
    except VirshError as e:
        conn["error"] = str(e)
        conn["severity"] = connection_severity(conn, opts.unreachable_is_error)
        return conn

    prev_samples = samples.get(uri, {})
    new_samples = {}
    for name in sorted(stats, key=str.lower):
        info, sample = domain_info(name, stats[name], autostart, prev_samples.get(name), now)
        if sample:
            new_samples[name] = sample
        if conn["local"] and info["active"]:
            info["uptime"] = etimes.get(name)
        conn["domains"].append(info)
    samples[uri] = new_samples

    running = [d for d in conn["domains"] if d["state"] in ("running", "blocked", "paused")]
    if running:
        with concurrent.futures.ThreadPoolExecutor(max_workers=min(8, len(running))) as pool:
            for d, addrs in zip(running, pool.map(lambda d: addresses(uri, d["name"], opts), running)):
                d["addresses"] = addrs
    # Running first, then by name.
    conn["domains"].sort(key=lambda d: (not d["active"], d["name"].lower()))
    conn["severity"] = connection_severity(conn, opts.unreachable_is_error)
    return conn


def local_etimes():
    try:
        out = subprocess.run(["ps", "-e", "-o", "etimes=,args="], capture_output=True, text=True, timeout=5).stdout
    except (OSError, subprocess.SubprocessError):
        return {}
    return parse_etimes("\n".join(l for l in out.splitlines() if "qemu" in l))


def cmd_status(opts):
    now = time.time()
    uris = [u.strip() for u in re.split(r"[\n,]", opts.uris or "") if u.strip()] or ["qemu:///system"]
    path = state_path(opts.instance) if opts.instance else None
    state = load_state(path) if path else {}
    samples = state.setdefault("samples", {})
    etimes = local_etimes() if any(is_local(u) for u in uris) else {}

    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, min(6, len(uris)))) as pool:
        connections = list(pool.map(lambda u: check_connection(u, opts, now, samples, etimes), uris))

    expected = {k: v for k, v in state.get("expected", {}).items() if now - v.get("t", 0) < EXPECT_WINDOW}
    notifications, state["notify"] = compute_notifications(connections, state.get("notify", {}), now, expected,
                                                           opts.notify_starts)
    state["expected"] = expected
    state["samples"] = {u: samples.get(u, {}) for u in uris}
    if path:
        try:
            save_state(path, state)
        except OSError:
            pass

    # Hide an empty, reachable session connection: most people only use qemu:///system.
    shown = [c for c in connections
             if not (c["reachable"] and not c["domains"] and c["uri"].startswith("qemu:///session"))]
    return {
        "version": SCHEMA_VERSION,
        "error": "",
        "severity": overall(connections),
        "running": sum(1 for c in connections for d in c["domains"] if d["active"]),
        "total": sum(len(c["domains"]) for c in connections),
        "connections": shown,
        "notifications": notifications if path else [],
        "tools": {"virsh": opts.virsh, "virtViewer": find_tool("virt-viewer"),
                  "virtManager": find_tool("virt-manager"), "karton": find_tool("karton")},
    }


def cmd_action(opts):
    if opts.op not in ACTIONS:
        return {"ok": False, "error": "unknown action %s" % opts.op}
    try:
        run_virsh(opts.uri, ACTIONS[opts.op] + [opts.domain], opts.virsh, max(opts.timeout, 30))
    except VirshError as e:
        return {"ok": False, "error": str(e)}
    if opts.instance and opts.op in EXPECTED:
        path = state_path(opts.instance)
        state = load_state(path)
        state.setdefault("expected", {})["%s|%s" % (opts.uri, opts.domain)] = {
            "state": EXPECTED[opts.op], "t": time.time()}
        try:
            save_state(path, state)
        except OSError:
            pass
    return {"ok": True, "error": ""}


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--virsh", default="virsh", help="virsh binary")
    p.add_argument("--timeout", type=int, default=10, help="per-call timeout in seconds")
    p.add_argument("--instance", default="", help="widget instance id; enables state (usage, notifications)")
    sub = p.add_subparsers(dest="command", required=True)
    s = sub.add_parser("status")
    s.add_argument("--uris", default="qemu:///system", help="connection URIs, comma or newline separated")
    s.add_argument("--unreachable-is-error", action="store_true")
    s.add_argument("--notify-starts", action="store_true", help="also notify when a domain starts")
    a = sub.add_parser("action")
    a.add_argument("uri")
    a.add_argument("domain")
    a.add_argument("op", choices=sorted(ACTIONS))
    opts = p.parse_args(argv)
    extend_path()
    opts.virsh = find_tool(opts.virsh) or opts.virsh
    out = cmd_status(opts) if opts.command == "status" else cmd_action(opts)
    json.dump(out, sys.stdout, separators=(",", ":"))
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
