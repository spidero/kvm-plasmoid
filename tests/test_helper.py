# SPDX-License-Identifier: GPL-3.0-or-later
import io
import json
import os
import sys
import unittest
from contextlib import redirect_stdout

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "package", "contents", "code"))
import helper  # noqa: E402


class AnalyzeTests(unittest.TestCase):
    def test_thresholds_and_order(self):
        items = helper.analyze([("/", 100, 50), ("/home", 100, 92), ("/data", 100, 99), ("/empty", 0, 0)], 90)
        self.assertEqual([(i["name"], i["severity"]) for i in items],
                         [("/data", "error"), ("/home", "warning"), ("/", "ok")])
        self.assertEqual(helper.overall(items), "error")
        self.assertEqual(helper.overall([]), "ok")


class EndToEndTests(unittest.TestCase):
    def test_status_json(self):
        buf = io.StringIO()
        with redirect_stdout(buf):
            self.assertEqual(helper.main(["status"]), 0)
        d = json.loads(buf.getvalue())
        self.assertEqual(d["version"], helper.SCHEMA_VERSION)
        self.assertIn(d["severity"], ("ok", "warning", "error"))


if __name__ == "__main__":
    unittest.main()
