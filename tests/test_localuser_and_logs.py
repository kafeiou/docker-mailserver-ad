import bz2
import sys
import tempfile
import unittest
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

import send_monthly_logs  # noqa: E402


class TestMonthlyLogsAndLocalUser(unittest.TestCase):
    def test_previous_month_yyyymm(self):
        self.assertEqual(send_monthly_logs.previous_month_yyyymm(date(2026, 12, 2)), "202611")
        self.assertEqual(send_monthly_logs.previous_month_yyyymm(date(2027, 1, 2)), "202612")
        self.assertEqual(send_monthly_logs.previous_month_yyyymm(date(2026, 3, 2)), "202602")

    def test_find_and_attach_bz2_and_raw_logs(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            d = Path(tmpdir)
            # Pre-compressed maillog
            maillog_bz2 = d / "maillog-20261130.bz2"
            maillog_bz2.write_bytes(bz2.compress(b"Nov 30 postfix/qmgr test log\n"))
            # Uncompressed secure log (should be bzip2-compressed on the fly)
            secure_raw = d / "secure-20261130"
            secure_raw.write_bytes(b"Nov 30 sshd auth log\n")
            # Unrelated month (must be ignored)
            (d / "maillog-20261031.bz2").write_bytes(bz2.compress(b"old\n"))

            files = send_monthly_logs.find_monthly_log_files(tmpdir, "202611")
            self.assertEqual([f.name for f in files], ["maillog-20261130.bz2", "secure-20261130"])

            msg = send_monthly_logs.build_monthly_log_email(
                recipient="postmaster@kafeiou.pw",
                sender="postmaster@kafeiou.pw",
                hostname="mail.kafeiou.pw",
                target_yyyymm="202611",
                files=files,
            )
            self.assertEqual(msg["To"], "postmaster@kafeiou.pw")
            self.assertIn("202611", msg["Subject"])

            attachments = list(msg.iter_attachments())
            self.assertEqual(len(attachments), 2)
            att_names = [a.get_filename() for a in attachments]
            self.assertEqual(att_names, ["maillog-20261130.bz2", "secure-20261130.bz2"])

            # Verify both attachments decompress cleanly with bz2
            self.assertIn(b"postfix/qmgr", bz2.decompress(attachments[0].get_payload(decode=True)))
            self.assertIn(b"sshd auth log", bz2.decompress(attachments[1].get_payload(decode=True)))

    def test_oversized_attachment_guardrail(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            d = Path(tmpdir)
            big = d / "maillog-20261130.bz2"
            big.write_bytes(b"BZh9" + b"0" * 2048)

            # Default (0 = unlimited, governed by Postfix message_size_limit) attaches file
            msg_unlimited = send_monthly_logs.build_monthly_log_email(
                recipient="postmaster@kafeiou.pw",
                sender="postmaster@kafeiou.pw",
                hostname="mail.kafeiou.pw",
                target_yyyymm="202611",
                files=[big],
            )
            self.assertEqual(len(list(msg_unlimited.iter_attachments())), 1)

            # Explicit positive limit skips oversized attachment
            msg = send_monthly_logs.build_monthly_log_email(
                recipient="postmaster@kafeiou.pw",
                sender="postmaster@kafeiou.pw",
                hostname="mail.kafeiou.pw",
                target_yyyymm="202611",
                files=[big],
                max_attach_bytes=512,
            )
            self.assertEqual(len(list(msg.iter_attachments())), 0)
            body = msg.get_body().get_content()
            self.assertIn("skipped", body)

    def test_config_wiring(self):
        aliases = (ROOT / "postfix_config" / "aliases").read_text(encoding="utf-8")
        self.assertIn("mailer-daemon  postmaster", aliases)
        self.assertIn("abuse          postmaster", aliases)
        self.assertNotIn("postmaster     SPAM_EMAIL", aliases)
        self.assertNotIn("\nroot ", aliases)

        main_cf = (ROOT / "postfix_config" / "main.cf").read_text(encoding="utf-8")
        self.assertIn("virtual_mailbox_maps = lmdb:/etc/postfix/local_mailboxes, ldap:/etc/postfix/ldap-users.cf", main_cf)

        for ldap_cf in ("ldap-users.cf", "ldap-aliases.cf", "ldap-local_only.cf", "ldap-local_only2.cf"):
            txt = (ROOT / "postfix_config" / ldap_cf).read_text(encoding="utf-8")
            self.assertIn("timeout = 5", txt, f"Missing timeout = 5 in {ldap_cf}")

        auth_conf = (ROOT / "dovecot" / "conf.d" / "10-auth.conf").read_text(encoding="utf-8")
        self.assertLess(
            auth_conf.index("!include auth-passwdfile.conf.ext"),
            auth_conf.index("!include auth-ldap.conf.ext"),
        )

        passwdfile_conf = (ROOT / "dovecot" / "conf.d" / "auth-passwdfile.conf.ext").read_text(encoding="utf-8")
        # Must NOT set result_failure = return-fail (would block unknown LDAP users from falling through)
        self.assertNotIn("result_failure = return-fail", passwdfile_conf)
        self.assertIn("/etc/dovecot/local-users", passwdfile_conf)
        self.assertIn("/etc/dovecot/local-userdb", passwdfile_conf)

        ldap_conf = (ROOT / "dovecot" / "dovecot-ldap.conf.ext").read_text(encoding="utf-8")
        self.assertIn("!(sAMAccountName=postmaster)", ldap_conf)
        self.assertIn("!(sAMAccountName=spam)", ldap_conf)

        localuser_sh = (ROOT / "scripts" / "localuser.sh").read_text(encoding="utf-8")
        self.assertIn("built-in system account and cannot be deleted", localuser_sh)
        self.assertIn("localuser add <username> <email>", localuser_sh)
        self.assertIn("user=%s", localuser_sh)

        postlogin_sh = (ROOT / "scripts" / "postlogin.sh").read_text(encoding="utf-8")
        self.assertIn('"-o" "nettimeout=3"', postlogin_sh)
        self.assertNotIn('HOST_IP="${HOST_IP:-127.0.0.1}"', postlogin_sh)

        logrotate = (ROOT / "logrotate.d" / "syslog-monthly").read_text(encoding="utf-8")
        self.assertIn("/var/log/maillog", logrotate)
        self.assertIn("/var/log/secure", logrotate)
        self.assertIn("monthly", logrotate)
        self.assertIn("/usr/bin/bzip2", logrotate)

        setup_sh = (ROOT / "setup.sh").read_text(encoding="utf-8")
        self.assertIn("0 6 2 * * root /usr/bin/python3 /usr/lib/dovecot/sieve-pipe/send_monthly_logs.py", setup_sh)
        self.assertIn("INITIAL BUILT-IN LOCAL ACCOUNTS", setup_sh)
        self.assertIn("Pure Local Mode (LDAP disabled)", setup_sh)
        self.assertIn('SPAM_EMAIL="spam@${DOMAIN_NAME}"', setup_sh)


if __name__ == "__main__":
    unittest.main()
