#!/usr/bin/env python3
"""
Monthly log archive mailer for docker-Postfix-AD.

Scheduled on the 2nd of every month (06:00) via /etc/cron.d/kafeiou-monthly-logs.
Collects the previous month's rotated /var/log/maillog and /var/log/secure files,
ensures they are bzip2-compressed (.bz2), and emails them to postmaster@<DOMAIN_NAME>.
"""

import argparse
import bz2
import os
import subprocess
import sys
from datetime import date, datetime, timedelta
from email.message import EmailMessage
from pathlib import Path
from typing import Dict, List, Optional, Tuple


DEFAULT_LOG_DIR = "/var/log"
DEFAULT_ENV_FILE = "/etc/dovecot/postlogin.env"
DEFAULT_MAX_ATTACH_MB = 0  # 0 = unlimited (governed by Postfix message_size_limit)
LOG_PREFIXES = ("maillog", "secure")


def load_env_file(path: str = DEFAULT_ENV_FILE) -> Dict[str, str]:
    env: Dict[str, str] = {}
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                env[k.strip()] = v.strip().strip('"').strip("'")
    except OSError:
        pass
    return env


def previous_month_yyyymm(today: Optional[date] = None) -> str:
    ref = today or date.today()
    first_of_this_month = ref.replace(day=1)
    last_of_prev_month = first_of_this_month - timedelta(days=1)
    return last_of_prev_month.strftime("%Y%m")


def find_monthly_log_files(log_dir: str, target_yyyymm: str) -> List[Path]:
    """
    Find rotated maillog and secure files matching target_yyyymm (e.g. '202611').
    Matches:
      - maillog-202611*.bz2 / secure-202611*.bz2
      - uncompressed maillog-202611* / secure-202611* (if not already compressed)
    Also matches files rotated on the 1st of the following month if dateyesterday wasn't used
    only when no target_yyyymm file exists for that prefix.
    """
    base = Path(log_dir)
    if not base.is_dir():
        return []

    selected: List[Path] = []
    for prefix in LOG_PREFIXES:
        bz2_matches = sorted(base.glob(f"{prefix}-{target_yyyymm}*.bz2"))
        if bz2_matches:
            selected.extend(bz2_matches)
            continue

        raw_matches = sorted(
            p for p in base.glob(f"{prefix}-{target_yyyymm}*")
            if p.is_file() and not p.name.endswith((".gz", ".xz", ".bz2"))
        )
        if raw_matches:
            selected.extend(raw_matches)

    return selected


def read_as_bz2(path: Path) -> Tuple[str, bytes]:
    """Return (filename.bz2, compressed_bytes) for a log file."""
    data = path.read_bytes()
    if path.name.endswith(".bz2"):
        return path.name, data
    return f"{path.name}.bz2", bz2.compress(data, compresslevel=9)


def build_monthly_log_email(
    recipient: str,
    sender: str,
    hostname: str,
    target_yyyymm: str,
    files: List[Path],
    max_attach_bytes: int = DEFAULT_MAX_ATTACH_MB * 1024 * 1024,
) -> EmailMessage:
    msg = EmailMessage()
    msg["From"] = f"Mail Server Log Archiver <{sender}>"
    msg["To"] = recipient
    msg["Subject"] = f"[{hostname}] Monthly System Logs ({target_yyyymm}) - maillog & secure"

    attached_lines: List[str] = []
    skipped_lines: List[str] = []
    attachments_to_add: List[Tuple[str, bytes]] = []
    total_attached = 0

    for fpath in files:
        try:
            att_name, payload = read_as_bz2(fpath)
        except OSError as exc:
            skipped_lines.append(f"  - {fpath}: failed to read ({exc})")
            continue

        size_bytes = len(payload)
        if max_attach_bytes > 0 and total_attached + size_bytes > max_attach_bytes:
            skipped_lines.append(
                f"  - {att_name} ({size_bytes / (1024 * 1024):.2f} MB) — skipped (exceeds {max_attach_bytes / (1024 * 1024):.0f} MB attachment limit; retrieve directly from {fpath})"
            )
            continue

        attachments_to_add.append((att_name, payload))
        total_attached += size_bytes
        attached_lines.append(f"  - {att_name} ({size_bytes / 1024:.1f} KB)")

    body_parts = [
        f"Host: {hostname}",
        f"Archive Month: {target_yyyymm}",
        f"Generated At: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}",
        "",
    ]

    if attached_lines:
        body_parts.append("Attached bzip2 log archives:")
        body_parts.extend(attached_lines)
    else:
        body_parts.append(f"No rotated maillog/secure files found for {target_yyyymm} in /var/log.")

    if skipped_lines:
        body_parts.append("")
        body_parts.append("Skipped files:")
        body_parts.extend(skipped_lines)

    msg.set_content("\n".join(body_parts) + "\n")

    for att_name, payload in attachments_to_add:
        msg.add_attachment(
            payload,
            maintype="application",
            subtype="x-bzip2",
            filename=att_name,
        )

    return msg


def send_via_sendmail(msg: EmailMessage, envelope_sender: str, sendmail_bin: str = "/usr/sbin/sendmail") -> None:
    proc = subprocess.run(
        [sendmail_bin, "-t", "-oi", "-f", envelope_sender],
        input=msg.as_bytes(),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if proc.returncode != 0:
        err = proc.stderr.decode("utf-8", errors="replace").strip()
        raise RuntimeError(f"sendmail failed (rc={proc.returncode}): {err}")


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Email previous month's bzip2 maillog & secure logs to postmaster.")
    parser.add_argument("--log-dir", default=DEFAULT_LOG_DIR, help="Log directory (default: /var/log)")
    parser.add_argument("--month", default="", help="Target month YYYYMM (default: previous month)")
    parser.add_argument("--dry-run", action="store_true", help="Print summary instead of sending email")
    args = parser.parse_args(argv)

    env = load_env_file()
    domain = os.environ.get("DOMAIN_NAME") or env.get("DOMAIN_NAME", "")
    hostname = os.environ.get("HOST_NAME") or env.get("HOST_NAME") or os.uname().nodename
    if not domain:
        print("ERROR: DOMAIN_NAME is not configured; cannot determine postmaster recipient.", file=sys.stderr)
        return 1

    recipient = f"postmaster@{domain}"
    target_yyyymm = args.month or previous_month_yyyymm()
    raw_max_mb = os.environ.get("LOG_REPORT_MAX_MB")
    if raw_max_mb is None or raw_max_mb == "":
        raw_max_mb = env.get("LOG_REPORT_MAX_MB", str(DEFAULT_MAX_ATTACH_MB))
    try:
        max_mb = int(raw_max_mb)
    except ValueError:
        max_mb = DEFAULT_MAX_ATTACH_MB
    files = find_monthly_log_files(args.log_dir, target_yyyymm)

    msg = build_monthly_log_email(
        recipient=recipient,
        sender=recipient,
        hostname=hostname,
        target_yyyymm=target_yyyymm,
        files=files,
        max_attach_bytes=max_mb * 1024 * 1024,
    )

    if args.dry_run:
        print(f"To: {recipient}")
        print(f"Subject: {msg['Subject']}")
        print(msg.get_body().get_content())
        return 0

    send_via_sendmail(msg, envelope_sender=recipient)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
