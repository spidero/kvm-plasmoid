# SPDX-License-Identifier: GPL-3.0-or-later
import io
import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout

ROOT = os.path.join(os.path.dirname(__file__), "..")
sys.path.insert(0, os.path.join(ROOT, "package", "contents", "code"))
import kvm_status as ks  # noqa: E402

DEMO = os.path.abspath(os.path.join(ROOT, "tools", "demo-virsh"))

DOMSTATS = """Domain: 'web'
  state.state=1
  state.reason=1
  cpu.time=30000000000
  balloon.current=4194304
  balloon.maximum=4194304
  balloon.available=4000000
  balloon.unused=1000000
  balloon.rss=3500000
  vcpu.current=2
  vcpu.maximum=2
  net.count=1
  net.0.rx.bytes=5000
  net.0.tx.bytes=1000
  block.count=2
  block.0.name=vda
  block.0.path=/var/lib/libvirt/images/web.qcow2
  block.0.capacity=21474836480
  block.0.allocation=1073741824
  block.0.rd.bytes=100
  block.0.wr.bytes=200
  block.1.name=sda
  block.1.path=/var/lib/libvirt/images/seed.iso
  block.1.capacity=378880

Domain: 'off'
  state.state=5
  balloon.maximum=1048576
  vcpu.maximum=1
"""


class ParseTests(unittest.TestCase):
    def test_domstats(self):
        d = ks.parse_domstats(DOMSTATS)
        self.assertEqual(sorted(d), ["off", "web"])
        self.assertEqual(d["web"]["cpu.time"], 30000000000)
        self.assertEqual(d["web"]["block.0.path"], "/var/lib/libvirt/images/web.qcow2")

    def test_domifaddr(self):
        text = (" vnet0      52:54:00:aa:bb:cc    ipv4         192.168.122.5/24\n"
                " -          -                    ipv6         fe80::1/64\n"
                " -          -                    ipv6         2001:db8::5/64\n"
                " lo         00:00:00:00:00:00    ipv4         127.0.0.1/8\n"
                " vnet0      52:54:00:aa:bb:cc    ipv4         192.168.122.5/24\n")
        self.assertEqual(ks.parse_domifaddr(text), ["192.168.122.5", "2001:db8::5"])
        self.assertEqual(ks.parse_domifaddr(""), [])

    def test_etimes(self):
        text = ("  3600 /usr/bin/qemu-system-x86_64 -name guest=web,debug-threads=on -S\n"
                "    42 qemu-system-x86_64 -name my,,vm -m 512\n"
                "    10 bash\n")
        self.assertEqual(ks.parse_etimes(text), {"web": 3600, "my,vm": 42})

    def test_uri_helpers(self):
        self.assertEqual(ks.no_prompt_uri("qemu:///system"), "qemu:///system")
        self.assertEqual(ks.no_prompt_uri("qemu+ssh://a@h/system"), "qemu+ssh://a@h/system?no_tty=1")
        self.assertEqual(ks.no_prompt_uri("qemu+ssh://h/system?keyfile=k"), "qemu+ssh://h/system?keyfile=k&no_tty=1")
        self.assertEqual(ks.ssh_jump("qemu+ssh://admin@homelab:2222/system"), "admin@homelab:2222")
        self.assertEqual(ks.ssh_jump("qemu:///system"), "")
        self.assertTrue(ks.is_local("qemu:///session"))
        self.assertFalse(ks.is_local("qemu+ssh://h/system"))
        self.assertEqual(ks.connection_label("qemu:///session"), "session")
        self.assertEqual(ks.connection_label("qemu+ssh://admin@homelab/system"), "homelab (system)")


class DomainTests(unittest.TestCase):
    def setUp(self):
        self.stats = ks.parse_domstats(DOMSTATS)

    def test_running_without_previous_sample(self):
        info, sample = ks.domain_info("web", self.stats["web"], {"web"}, None, 1000.0)
        self.assertEqual((info["state"], info["active"], info["autostart"], info["vcpus"]), ("running", True, True, 2))
        self.assertEqual(info["memoryMiB"], 4096)
        self.assertEqual(info["memoryUsedMiB"], round(3000000 / 1024))  # available - unused
        self.assertIsNone(info["cpuPercent"])
        self.assertEqual([d["name"] for d in info["disks"]], ["vda"])  # ISO skipped
        self.assertEqual(sample["cpu"], 30000000000)

    def test_rates_from_previous_sample(self):
        prev = {"t": 990.0, "cpu": 20000000000, "rx": 0, "tx": 0, "rd": 0, "wr": 0}
        info, _ = ks.domain_info("web", self.stats["web"], set(), prev, 1000.0)
        self.assertEqual(info["cpuPercent"], 50)  # 10 s of CPU over 10 s and 2 vCPUs
        self.assertEqual((info["netRx"], info["netTx"], info["diskRead"], info["diskWrite"]), (500, 100, 10, 20))
        # A restarted domain (counters reset) gives no rate instead of a negative one.
        prev = {"t": 990.0, "cpu": 99000000000, "rx": 10 ** 9, "tx": 0, "rd": 0, "wr": 0}
        info, _ = ks.domain_info("web", self.stats["web"], set(), prev, 1000.0)
        self.assertIsNone(info["cpuPercent"])
        self.assertIsNone(info["netRx"])

    def test_rss_fallback(self):
        s = dict(self.stats["web"])
        del s["balloon.available"]
        info, _ = ks.domain_info("web", s, set(), None, 1.0)
        self.assertEqual(info["memoryUsedMiB"], round(3500000 / 1024))

    def test_paused_on_io_error(self):
        s = dict(self.stats["web"], **{"state.state": 3, "state.reason": 5})
        info, _ = ks.domain_info("web", s, set(), None, 1.0)
        self.assertEqual((info["state"], info["reason"]), ("paused", "ioerror"))
        self.assertEqual(ks.domain_severity(info), "error")
        s["state.reason"] = 1  # paused by the user
        info, _ = ks.domain_info("web", s, set(), None, 1.0)
        self.assertEqual((info["reason"], ks.domain_severity(info)), ("", "warning"))

    def test_shut_off(self):
        info, sample = ks.domain_info("off", self.stats["off"], set(), None, 1.0)
        self.assertEqual((info["state"], info["active"], info["memoryMiB"]), ("shutoff", False, 1024))
        self.assertIsNone(sample)

    def test_severity(self):
        conn = {"reachable": True, "domains": [{"state": "running", "active": True}, {"state": "paused", "active": True}]}
        self.assertEqual(ks.connection_severity(conn), "warning")
        conn["domains"].append({"state": "crashed", "active": False})
        self.assertEqual(ks.connection_severity(conn), "error")
        self.assertEqual(ks.connection_severity({"reachable": False}), "offline")
        self.assertEqual(ks.connection_severity({"reachable": False}, True), "error")

    def test_overall(self):
        idle = {"reachable": True, "severity": "ok", "domains": [{"active": False}]}
        busy = {"reachable": True, "severity": "ok", "domains": [{"active": True}]}
        down = {"reachable": False, "severity": "offline", "domains": []}
        self.assertEqual(ks.overall([idle]), "idle")
        self.assertEqual(ks.overall([idle, busy, down]), "ok")
        self.assertEqual(ks.overall([down]), "offline")
        self.assertEqual(ks.overall([dict(busy, severity="warning")]), "warning")


class NotificationTests(unittest.TestCase):
    def conn(self, **states):
        return {"uri": "qemu:///system", "label": "system", "reachable": True,
                "domains": [{"name": n, "state": s} for n, s in states.items()]}

    def test_baseline_then_changes(self):
        out, state = ks.compute_notifications([self.conn(a="running", b="running")], {}, 100, {})
        self.assertEqual(out, [])
        out, state = ks.compute_notifications([self.conn(a="shutoff", b="crashed")], state, 110, {})
        self.assertEqual([(n["domain"], n["kind"], n["severity"]) for n in out],
                         [("a", "stopped", "warning"), ("b", "crashed", "error")])
        # Starts are quiet by default.
        out, state = ks.compute_notifications([self.conn(a="running", b="crashed")], state, 120, {})
        self.assertEqual(out, [])
        out, _ = ks.compute_notifications([self.conn(a="running", b="running")], state, 130, {}, notify_starts=True)
        self.assertEqual([(n["domain"], n["kind"]) for n in out], [("b", "started")])

    def test_own_actions_are_not_notified(self):
        _, state = ks.compute_notifications([self.conn(a="running")], {}, 100, {})
        expected = {"qemu:///system|a": {"state": "shutoff", "t": 95}}
        out, _ = ks.compute_notifications([self.conn(a="shutoff")], state, 110, expected)
        self.assertEqual(out, [])
        out, _ = ks.compute_notifications([self.conn(a="shutoff")], state, 110 + ks.EXPECT_WINDOW, expected)
        self.assertEqual(len(out), 1)

    def test_unreachable_keeps_state(self):
        _, state = ks.compute_notifications([self.conn(a="running")], {}, 100, {})
        down = {"uri": "qemu:///system", "label": "system", "reachable": False, "domains": []}
        out, state = ks.compute_notifications([down], state, 110, {})
        self.assertEqual((out, state["qemu:///system"]), ([], {"a": "running"}))


class EndToEndTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        os.environ["XDG_CACHE_HOME"] = self.tmp.name

    def tearDown(self):
        del os.environ["XDG_CACHE_HOME"]
        os.environ.pop("DEMO_CRASH", None)
        self.tmp.cleanup()

    def run_main(self, *args):
        buf = io.StringIO()
        with redirect_stdout(buf):
            self.assertEqual(ks.main(["--virsh", DEMO] + list(args)), 0)
        return json.loads(buf.getvalue())

    def test_status(self):
        d = self.run_main("status", "--uris", "qemu:///system,qemu:///session,qemu+ssh://admin@homelab/system,"
                                              "qemu+ssh://unreachable/system")
        self.assertEqual([c["label"] for c in d["connections"]],
                         ["system", "homelab (system)", "unreachable (system)"])  # empty session hidden
        system, homelab, down = d["connections"]
        self.assertEqual(system["severity"], "warning")  # win11 is paused
        self.assertEqual([x["name"] for x in system["domains"]][:3], ["db-01", "web-01", "win11"])
        web = system["domains"][1]
        self.assertEqual((web["addresses"], web["autostart"]), (["192.168.122.21"], True))
        self.assertEqual(homelab["sshJump"], "admin@homelab")
        self.assertIn("No route to host", down["error"])
        self.assertEqual((d["severity"], d["running"], d["total"]), ("warning", 5, 8))
        self.assertEqual(d["notifications"], [])  # no --instance

    def test_usage_and_crash_notification(self):
        uris = "qemu:///system"
        first = self.run_main("--instance", "t", "status", "--uris", uris)
        self.assertIsNone(first["connections"][0]["domains"][0]["cpuPercent"])
        second = self.run_main("--instance", "t", "status", "--uris", uris)
        self.assertIsNotNone(second["connections"][0]["domains"][0]["cpuPercent"])
        os.environ["DEMO_CRASH"] = "1"
        third = self.run_main("--instance", "t", "status", "--uris", uris)
        self.assertEqual([(n["domain"], n["kind"]) for n in third["notifications"]], [("build-runner", "crashed")])
        self.assertEqual(third["severity"], "error")

    def test_action_records_expected_state(self):
        self.assertTrue(self.run_main("--instance", "t", "action", "qemu:///system", "web-01", "shutdown")["ok"])
        state = ks.load_state(ks.state_path("t"))
        self.assertEqual(state["expected"]["qemu:///system|web-01"]["state"], "shutoff")
        bad = self.run_main("action", "qemu+ssh://unreachable/system", "x", "start")
        self.assertFalse(bad["ok"])
        self.assertIn("No route to host", bad["error"])


if __name__ == "__main__":
    unittest.main()
