#!/usr/bin/env python3
"""
Runtime Software Bill of Materials (SBOM) collector & exporter for docker-Postfix-AD.

Pure Python 3 standard library (zero external dependencies).
Collects:
  - Runtime environment summary (OS, Kernel, Arch, OpenSSL, Crypto Policy, Python)
  - Core mail server services (Postfix, Dovecot, Rspamd, ClamAV, OpenDKIM, Valkey, Unbound, Supervisor, OpenSSL)
  - Custom project scripts & Lua modules
  - Installed system RPM packages (via `rpm -qa`) with standard `pkg:rpm/rocky/...` PURLs

Supports exporting to:
  - Native JSON cache (`/var/lib/rspamd/sbom-cache.json`)
  - CycloneDX 1.5 JSON (for Trivy / Grype / Dependency-Track vulnerability scanning)
  - CSV (for spreadsheet / audit review)
"""

import argparse
import csv
import io
import json
import os
import platform
import subprocess
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple
from urllib.parse import quote


DEFAULT_OUTPUT_PATH = "/var/lib/rspamd/sbom-cache.json"

CORE_SERVICE_SPECS: List[Tuple[str, str, List[str]]] = [
    ("postfix", "MTA (SMTP Mail Transfer Agent)", ["postfix"]),
    ("dovecot", "MDA (IMAP / POP3 / LMTP / Sieve)", ["dovecot", "dovecot-pigeonhole"]),
    ("rspamd", "Anti-Spam & DKIM/ARC Filter", ["rspamd"]),
    ("clamav", "Antivirus Engine (ClamAV / clamd)", ["clamav", "clamd"]),
    ("opendkim", "DKIM Signing Milter", ["opendkim"]),
    ("valkey", "In-Memory Cache & Dedup Store (Valkey / Redis)", ["valkey"]),
    ("unbound", "Local Recursive DNS Resolver", ["unbound"]),
    ("openssl", "TLS / Cryptography Library", ["openssl", "openssl-libs"]),
    ("supervisor", "Process Manager (supervisord)", ["supervisor"]),
    ("python3", "Python Runtime", ["python3"]),
]

CUSTOM_COMPONENT_PATHS: List[Tuple[str, str, str]] = [
    ("scripts", "handle_autoreply.py", "/usr/lib/dovecot/sieve-pipe/handle_autoreply.py"),
    ("scripts", "handle_recall.py", "/usr/lib/dovecot/sieve-pipe/handle_recall.py"),
    ("scripts", "delayed_queue_daemon.py", "/usr/lib/dovecot/sieve-pipe/delayed_queue_daemon.py"),
    ("scripts", "generate_sbom.py", "/usr/lib/dovecot/sieve-pipe/generate_sbom.py"),
    ("scripts", "postlogin.sh", "/usr/lib/dovecot/postlogin.sh"),
    ("rspamd-lua", "dedup.lua", "/etc/rspamd/kafeiou.d/dedup.lua"),
    ("rspamd-lua", "quarantine_redirect.lua", "/etc/rspamd/kafeiou.d/quarantine_redirect.lua"),
    ("rspamd-lua", "sbom_map.lua", "/etc/rspamd/kafeiou.d/sbom_map.lua"),
]


def _run_cmd(cmd: List[str], timeout: int = 10) -> str:
    try:
        proc = subprocess.run(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=timeout,
            check=False,
        )
        if proc.returncode == 0:
            return proc.stdout.strip()
    except Exception:
        pass
    return ""


def _read_os_release(path: str = "/etc/os-release") -> Dict[str, str]:
    info: Dict[str, str] = {}
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, val = line.split("=", 1)
                info[key.strip()] = val.strip().strip('"').strip("'")
    except OSError:
        pass
    return info


def build_rpm_purl(name: str, version: str, release: str, arch: str, distro_id: str = "rocky") -> str:
    ver_full = f"{version}-{release}" if release else version
    purl = f"pkg:rpm/{quote(distro_id.lower())}/{quote(name)}@{quote(ver_full)}"
    if arch and arch != "(none)":
        purl += f"?arch={quote(arch)}"
    return purl


def parse_rpm_qa_output(raw_output: str, distro_id: str = "rocky") -> List[Dict[str, str]]:
    packages: List[Dict[str, str]] = []
    if not raw_output:
        return packages
    for line in raw_output.splitlines():
        line = line.strip()
        if not line:
            continue
        parts = line.split("\t")
        if len(parts) < 5:
            continue
        name, version, release, arch, vendor = parts[:5]
        license_str = parts[5] if len(parts) > 5 else ""
        ver_full = f"{version}-{release}" if release else version
        packages.append(
            {
                "category": "rpm",
                "group": vendor if vendor and vendor != "(none)" else distro_id,
                "name": name,
                "version": ver_full,
                "arch": "" if arch == "(none)" else arch,
                "license": "" if license_str == "(none)" else license_str,
                "purl": build_rpm_purl(name, version, release, arch, distro_id),
            }
        )
    packages.sort(key=lambda x: (x["name"].lower(), x["version"]))
    return packages


def collect_rpm_packages(distro_id: str = "rocky") -> List[Dict[str, str]]:
    raw = _run_cmd(
        [
            "rpm",
            "-qa",
            "--qf",
            "%{NAME}\t%{VERSION}\t%{RELEASE}\t%{ARCH}\t%{VENDOR}\t%{LICENSE}\n",
        ],
        timeout=20,
    )
    return parse_rpm_qa_output(raw, distro_id=distro_id)


def collect_core_services(rpm_packages: List[Dict[str, str]]) -> List[Dict[str, str]]:
    rpm_index: Dict[str, Dict[str, str]] = {}
    for pkg in rpm_packages:
        rpm_index.setdefault(pkg["name"].lower(), pkg)

    services: List[Dict[str, str]] = []
    for svc_key, role_desc, candidate_pkgs in CORE_SERVICE_SPECS:
        matched = None
        for cand in candidate_pkgs:
            if cand.lower() in rpm_index:
                matched = rpm_index[cand.lower()]
                break
        if matched:
            services.append(
                {
                    "category": "core-service",
                    "group": role_desc,
                    "name": matched["name"],
                    "version": matched["version"],
                    "status": "INSTALLED",
                    "purl": matched["purl"],
                }
            )
        else:
            services.append(
                {
                    "category": "core-service",
                    "group": role_desc,
                    "name": svc_key,
                    "version": "unknown",
                    "status": "NOT_FOUND",
                    "purl": "",
                }
            )
    return services


def collect_custom_components() -> List[Dict[str, str]]:
    items: List[Dict[str, str]] = []
    for group, name, path in CUSTOM_COMPONENT_PATHS:
        exists = os.path.isfile(path)
        mtime = ""
        if exists:
            try:
                ts = os.path.getmtime(path)
                mtime = datetime.fromtimestamp(ts, tz=timezone.utc).strftime("%Y-%m-%d")
            except OSError:
                mtime = ""
        items.append(
            {
                "category": "custom",
                "group": group,
                "name": name,
                "version": mtime or "bundled",
                "status": "ACTIVE" if exists else "MISSING",
                "path": path,
                "purl": "",
            }
        )
    return items


def collect_environment(os_release: Optional[Dict[str, str]] = None) -> Dict[str, str]:
    os_info = os_release if os_release is not None else _read_os_release()
    pretty_os = os_info.get("PRETTY_NAME") or f"{platform.system()} {platform.release()}"
    distro_id = os_info.get("ID") or "rocky"
    openssl_ver = _run_cmd(["openssl", "version"]) or "unknown"
    crypto_policy = _run_cmd(["update-crypto-policies", "--show"]) or "unknown"
    rspamd_ver_raw = _run_cmd(["rspamd", "--version"])
    rspamd_ver = rspamd_ver_raw.splitlines()[0].strip() if rspamd_ver_raw else "unknown"
    hostname = platform.node() or os.environ.get("HOSTNAME", "unknown")

    return {
        "app_name": "docker-Postfix-AD",
        "hostname": hostname,
        "os_name": pretty_os,
        "os_id": distro_id,
        "kernel": platform.release(),
        "arch": platform.machine(),
        "openssl_version": openssl_ver,
        "crypto_policy": crypto_policy,
        "rspamd_version": rspamd_ver,
        "python_version": platform.python_version(),
    }


def build_sbom(rpm_packages: Optional[List[Dict[str, str]]] = None) -> Dict[str, Any]:
    os_release = _read_os_release()
    env = collect_environment(os_release=os_release)
    pkgs = rpm_packages if rpm_packages is not None else collect_rpm_packages(distro_id=env["os_id"])
    core_services = collect_core_services(pkgs)
    custom_components = collect_custom_components()

    return {
        "schema_version": "1.0",
        "generated_at": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
        "environment": env,
        "summary": {
            "core_services_count": len(core_services),
            "custom_components_count": len(custom_components),
            "rpm_packages_count": len(pkgs),
        },
        "core_services": core_services,
        "custom_components": custom_components,
        "rpm_packages": pkgs,
    }


def export_cyclonedx_json(sbom: Dict[str, Any]) -> str:
    env = sbom.get("environment", {})
    components: List[Dict[str, Any]] = []
    seen_purls = set()

    # Operating system component
    components.append(
        {
            "type": "operating-system",
            "name": env.get("os_name", "Linux"),
            "version": env.get("kernel", "unknown"),
        }
    )

    # RPM packages (authoritative PURLs for CVE scanners like Trivy / Grype)
    for pkg in sbom.get("rpm_packages", []):
        comp: Dict[str, Any] = {
            "type": "library",
            "group": pkg.get("group", ""),
            "name": pkg.get("name", ""),
            "version": pkg.get("version", "unknown"),
        }
        if pkg.get("purl"):
            comp["purl"] = pkg["purl"]
            seen_purls.add(pkg["purl"])
        if pkg.get("license"):
            comp["licenses"] = [{"license": {"name": pkg["license"]}}]
        components.append(comp)

    # Custom scripts/modules
    for item in sbom.get("custom_components", []):
        components.append(
            {
                "type": "file",
                "group": item.get("group", "custom"),
                "name": item.get("name", ""),
                "version": item.get("version", "bundled"),
            }
        )

    doc = {
        "bomFormat": "CycloneDX",
        "specVersion": "1.5",
        "serialNumber": f"urn:uuid:{uuid.uuid4()}",
        "version": 1,
        "metadata": {
            "timestamp": sbom.get("generated_at", datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")),
            "component": {
                "type": "application",
                "name": env.get("app_name", "docker-Postfix-AD"),
                "version": env.get("os_name", "unknown"),
            },
        },
        "components": components,
    }
    return json.dumps(doc, indent=2, ensure_ascii=False)


def export_csv(sbom: Dict[str, Any]) -> str:
    buf = io.StringIO()
    writer = csv.writer(buf)
    writer.writerow(["Category", "Group / Role", "Name", "Version", "Arch / Status", "PURL"])

    for item in sbom.get("core_services", []):
        writer.writerow(
            [
                "core-service",
                item.get("group", ""),
                item.get("name", ""),
                item.get("version", ""),
                item.get("status", ""),
                item.get("purl", ""),
            ]
        )

    for item in sbom.get("custom_components", []):
        writer.writerow(
            [
                "custom",
                item.get("group", ""),
                item.get("name", ""),
                item.get("version", ""),
                item.get("status", ""),
                item.get("purl", ""),
            ]
        )

    for pkg in sbom.get("rpm_packages", []):
        writer.writerow(
            [
                "rpm",
                pkg.get("group", ""),
                pkg.get("name", ""),
                pkg.get("version", ""),
                pkg.get("arch", ""),
                pkg.get("purl", ""),
            ]
        )

    return buf.getvalue()


def write_atomic(path: str, content: str) -> None:
    target = Path(path)
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_suffix(target.suffix + ".tmp")
    tmp.write_text(content, encoding="utf-8")
    os.replace(tmp, target)


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Generate runtime SBOM for docker-Postfix-AD")
    parser.add_argument(
        "--output",
        default=DEFAULT_OUTPUT_PATH,
        help=f"Output file path (default: {DEFAULT_OUTPUT_PATH}; use '-' for stdout)",
    )
    parser.add_argument(
        "--format",
        choices=["json", "cyclonedx", "csv"],
        default="json",
        help="Output format (default: json)",
    )
    args = parser.parse_args(argv)

    sbom = build_sbom()
    if args.format == "cyclonedx":
        payload = export_cyclonedx_json(sbom)
    elif args.format == "csv":
        payload = export_csv(sbom)
    else:
        payload = json.dumps(sbom, indent=2, ensure_ascii=False)

    if args.output == "-":
        sys.stdout.write(payload + ("\n" if not payload.endswith("\n") else ""))
    else:
        write_atomic(args.output, payload)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
