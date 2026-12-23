"""Check that the Xcode app includes the whole executable, including runtime registration."""
from collections import Counter
import json
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]


class IPhoneProjectTests(unittest.TestCase):
    def test_registration_source_in_spec(self):
        spec = (ROOT / "iphone.yml").read_text()
        self.assertIn("- path: vendor/x86recomp/src/runtime/lifted_table.cpp", spec)

    def test_app_sources_match_cmake(self):
        project = ROOT / "LibertyPC.xcodeproj/project.pbxproj"
        commands = ROOT / "out/apple/build-ios/compile_commands.json"
        if not project.exists() or not commands.exists():
            self.skipTest("requires a prepared iOS checkout")
        # Filter by target, not by source directory. The registration object
        # belongs to gtaiv_lifted but lives outside generated/ and src/.
        targets = ("gtaiv", "iphone_launcher", "gtaiv_lifted")
        expected = Counter(Path(row["file"]).name for row in json.loads(commands.read_text())
                           if any(f"/{target}.dir/" in row["command"] for target in targets))
        self.assertEqual(expected["lifted_table.cpp"], 1)
        self.assertEqual(expected["table.cpp"], 1)
        phase = project.read_text().split("/* Begin PBXSourcesBuildPhase section */")[1]
        phase = phase.split("/* End PBXSourcesBuildPhase section */")[0]
        actual = Counter(re.findall(r"/\* (\S+) in Sources \*/", phase))
        self.assertEqual(expected - actual, Counter(), "missing Xcode source files")
        self.assertEqual(actual - expected, Counter(), "unexpected or duplicate Xcode source files")
