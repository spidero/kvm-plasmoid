#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Backend helper for the KVM Virtual Machines plasmoid.

The QML side runs this script (Python stdlib only) and renders the JSON it prints.
Keep the analysis in pure functions so it can be unit tested without the desktop.

Example: disk usage of the mounted filesystems. Replace with the real data source.
"""

import argparse
import json
import os
import shutil
import sys

SCHEMA_VERSION = 1
SEVERITY_ORDER = {"ok": 0, "warning": 1, "error": 2}

# plasmashell often has a shorter PATH than an interactive shell; add the usual tool locations.
EXTRA_PATH_DIRS = ["~/.local/bin", "~/bin", "/usr/local/bin", "/snap/bin", "/home/linuxbrew/.linuxbrew/bin"]


def extend_path():
    parts = os.environ.get("PATH", "").split(os.pathsep)
    for d in EXTRA_PATH_DIRS:
        d = os.path.expanduser(d)
        if d not in parts and os.path.isdir(d):
            parts.append(d)
    os.environ["PATH"] = os.pathsep.join(p for p in parts if p)


def read_mounts(path="/proc/mounts"):
    """Mount points of real filesystems."""
    skip = {"proc", "sysfs", "tmpfs", "devtmpfs", "devpts", "cgroup", "cgroup2", "overlay", "squashfs",
            "securityfs", "pstore", "debugfs", "tracefs", "configfs", "fusectl", "mqueue", "hugetlbfs",
            "bpf", "autofs", "efivarfs", "ramfs", "nsfs", "binfmt_misc", "fuse.portal", "fuse.gvfsd-fuse"}
    out = []
    with open(path) as f:
        for line in f:
            fields = line.split()
            if len(fields) >= 3 and fields[2] not in skip and fields[1] not in out:
                out.append(fields[1].replace("\\040", " "))
    return out


def analyze(usages, warn_percent):
    """usages: [(mount, total, used)] -> items with percent and severity, worst first."""
    items = []
    for mount, total, used in usages:
        if total <= 0:
            continue
        percent = round(used * 100 / total)
        severity = "error" if percent >= 98 else "warning" if percent >= warn_percent else "ok"
        items.append({"name": mount, "percent": percent, "severity": severity})
    items.sort(key=lambda i: (-SEVERITY_ORDER[i["severity"]], -i["percent"], i["name"]))
    return items


def overall(items):
    worst = "ok"
    for i in items:
        worst = max(worst, i["severity"], key=SEVERITY_ORDER.get)
    return worst


def cmd_status(opts):
    usages = []
    for mount in read_mounts():
        try:
            u = shutil.disk_usage(mount)
            usages.append((mount, u.total, u.used))
        except OSError:
            continue
    items = analyze(usages, opts.warn_percent)
    return {"version": SCHEMA_VERSION, "error": "", "severity": overall(items), "items": items}


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="command", required=True)
    s = sub.add_parser("status")
    s.add_argument("--warn-percent", type=int, default=90)
    opts = p.parse_args(argv)
    extend_path()
    try:
        out = cmd_status(opts)
    except OSError as e:
        out = {"version": SCHEMA_VERSION, "error": str(e), "severity": "error", "items": []}
    json.dump(out, sys.stdout, separators=(",", ":"))
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
