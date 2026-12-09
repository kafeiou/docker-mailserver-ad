import csv
import io
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

import generate_sbom  # noqa: E402


SAMPLE_RPM_QA = "\n".join(
    [
        "openssl\t3.2.2\t6.el10_0\tx86_64\tRocky Enterprise Software Foundation\tApache-2.0",
        "postfix\t3.8.5\t4.el10\tx86_64\tRocky Enterprise Software Foundation\tIBM and EPL-2.0",
        "rspamd\t3.11.0\t1.el10\tx86_64\tRspamd\tApache-2.0",
        "dovecot\t2.3.21\t10.el10\tx86_64\tRocky Enterprise Software Foundation\tMIT and LGPLv2",
        "gpg-pubkey\t350d275d\t62a1d88a\t(none)\t(none)\tpubkey",
    ]
)


class TestGenerateSbom(unittest.TestCase):
    def test_build_rpm_purl(self):
        purl = generate_sbom.build_rpm_purl("openssl", "3.2.2", "6.el10_0", "x86_64", "rocky")
        self.assertEqual(purl, "pkg:rpm/rocky/openssl@3.2.2-6.el10_0?arch=x86_64")

        purl_noarch = generate_sbom.build_rpm_purl("gpg-pubkey", "350d275d", "62a1d88a", "(none)", "rocky")
        self.assertEqual(purl_noarch, "pkg:rpm/rocky/gpg-pubkey@350d275d-62a1d88a")

    def test_parse_rpm_qa_output_sorted_and_cleaned(self):
        pkgs = generate_sbom.parse_rpm_qa_output(SAMPLE_RPM_QA, distro_id="rocky")
        self.assertEqual(len(pkgs), 5)
        names = [p["name"] for p in pkgs]
        self.assertEqual(names, sorted(names, key=str.lower))

        openssl = next(p for p in pkgs if p["name"] == "openssl")
        self.assertEqual(openssl["version"], "3.2.2-6.el10_0")
        self.assertEqual(openssl["arch"], "x86_64")
        self.assertEqual(openssl["license"], "Apache-2.0")
        self.assertEqual(openssl["purl"], "pkg:rpm/rocky/openssl@3.2.2-6.el10_0?arch=x86_64")

        pubkey = next(p for p in pkgs if p["name"] == "gpg-pubkey")
        self.assertEqual(pubkey["arch"], "")
        self.assertEqual(pubkey["group"], "rocky")

    def test_collect_core_services(self):
        pkgs = generate_sbom.parse_rpm_qa_output(SAMPLE_RPM_QA, distro_id="rocky")
        services = generate_sbom.collect_core_services(pkgs)
        by_name = {s["name"]: s for s in services}

        self.assertEqual(by_name["postfix"]["status"], "INSTALLED")
        self.assertEqual(by_name["postfix"]["version"], "3.8.5-4.el10")
        self.assertEqual(by_name["rspamd"]["status"], "INSTALLED")
        self.assertEqual(by_name["clamav"]["status"], "NOT_FOUND")

    def test_export_cyclonedx_1_5(self):
        pkgs = generate_sbom.parse_rpm_qa_output(SAMPLE_RPM_QA, distro_id="rocky")
        sbom = generate_sbom.build_sbom(rpm_packages=pkgs)
        raw = generate_sbom.export_cyclonedx_json(sbom)
        doc = json.loads(raw)

        self.assertEqual(doc["bomFormat"], "CycloneDX")
        self.assertEqual(doc["specVersion"], "1.5")
        self.assertTrue(doc["serialNumber"].startswith("urn:uuid:"))
        self.assertEqual(doc["metadata"]["component"]["name"], "docker-Postfix-AD")

        purls = {c.get("purl") for c in doc["components"] if c.get("purl")}
        self.assertIn("pkg:rpm/rocky/openssl@3.2.2-6.el10_0?arch=x86_64", purls)
        self.assertIn("pkg:rpm/rocky/rspamd@3.11.0-1.el10?arch=x86_64", purls)

    def test_export_csv(self):
        pkgs = generate_sbom.parse_rpm_qa_output(SAMPLE_RPM_QA, distro_id="rocky")
        sbom = generate_sbom.build_sbom(rpm_packages=pkgs)
        raw = generate_sbom.export_csv(sbom)
        rows = list(csv.reader(io.StringIO(raw)))

        self.assertEqual(rows[0], ["Category", "Group / Role", "Name", "Version", "Arch / Status", "PURL"])
        rpm_rows = [r for r in rows[1:] if r[0] == "rpm"]
        self.assertEqual(len(rpm_rows), 5)

    def test_sbom_webui_and_lua_security_wiring(self):
        html = (ROOT / "rspamd_www" / "sbom.html").read_text(encoding="utf-8")
        lua = (ROOT / "rspamd" / "kafeiou.d" / "sbom_map.lua").read_text(encoding="utf-8")
        local_lua = (ROOT / "rspamd" / "rspamd.local.lua").read_text(encoding="utf-8")

        # Must use Rspamd password-protected /maps and /getmap endpoints
        self.assertIn('"/maps?_="', html)
        self.assertIn('"/getmap?_="', html)
        self.assertIn('"Password": password', html)

        # Must register sbom-cache.json via official add_map API
        self.assertIn("sbom-cache.json", lua)
        self.assertIn("rspamd_config:add_map", lua)
        self.assertIn("sbom_map.lua", local_lua)


if __name__ == "__main__":
    unittest.main()
