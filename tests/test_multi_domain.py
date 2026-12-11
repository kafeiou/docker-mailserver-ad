import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


class TestMultiDomainManagement(unittest.TestCase):
    def test_maildomain_cli_capabilities_and_guardrails(self):
        script = (ROOT / "scripts" / "maildomain.sh").read_text(encoding="utf-8")
        # Subcommands
        for cmd in ("cmd_list", "cmd_add", "cmd_dkim", "cmd_check", "cmd_del"):
            self.assertIn(cmd, script)

        # Legacy primary DKIM path adoption + 2048-bit keygen
        self.assertIn("${OPENDKIM_DIR}/keys/default.private", script)
        self.assertIn("${OPENDKIM_DIR}/keys/${dom}/default.private", script)
        self.assertIn("opendkim-genkey -b 2048 -r -s default", script)
        self.assertIn("${RSPAMD_DKIM_DIR}/${dom}.dkim.key", script)

        # Per-domain decoupled built-in accounts & aliases
        self.assertIn('pm_user="postmaster_${dom}"', script)
        self.assertIn('sp_user="spam_${dom}"', script)
        self.assertIn("abuse@%s\\tpostmaster@%s", script)
        self.assertIn("mailer-daemon@%s\\tpostmaster@%s", script)

        # Guardrails: cannot delete PRIMARY, preserves /home/vmail
        self.assertIn("Cannot delete PRIMARY domain", script)
        self.assertIn("LOCALUSER_ALLOW_BUILTIN_DEL=1", script)
        self.assertIn("were preserved", script)

    def test_localuser_protects_all_hosted_domain_builtins(self):
        script = (ROOT / "scripts" / "localuser.sh").read_text(encoding="utf-8")
        self.assertIn("/etc/postfix/domains", script)
        self.assertIn("LOCALUSER_ALLOW_BUILTIN_DEL", script)
        self.assertIn("built-in system account and cannot be deleted", script)

    def test_rspamd_per_domain_quarantine_lua(self):
        lua = (ROOT / "rspamd" / "kafeiou.d" / "quarantine_redirect.lua").read_text(encoding="utf-8")
        self.assertIn("load_hosted_domains", lua)
        self.assertIn("/etc/postfix/domains", lua)
        self.assertIn("task:get_recipients('smtp')", lua)
        self.assertIn("'spam@' .. dom", lua)
        self.assertIn("reply.del_rcpt", lua)
        self.assertIn("reply.add_rcpt", lua)
        self.assertIn("task:set_milter_reply(reply)", lua)
        self.assertIn("DEFAULT_QUARANTINE_TARGET", lua)

        mhc = (ROOT / "postfix_config" / "milter_header_checks").read_text(encoding="utf-8")
        self.assertNotIn("REDIRECT SPAM_EMAIL", mhc)

    def test_sieve_per_domain_spam_routing_and_antiloop(self):
        sieve = (ROOT / "dovecot" / "sieve" / "global" / "autoreply_handler.sieve").read_text(encoding="utf-8")
        self.assertIn('if not envelope :localpart :is "to" "spam"', sieve)
        self.assertIn('if envelope :domain :matches "to" "*"', sieve)
        self.assertIn('redirect :copy "spam@${rcpt_domain}"', sieve)
        self.assertIn('fileinto :create "Junk"', sieve)

    def test_dockerfile_and_setup_wiring(self):
        dockerfile = (ROOT / "Dockerfile").read_text(encoding="utf-8")
        self.assertIn("/usr/local/bin/maildomain", dockerfile)
        self.assertIn("/usr/local/share/kafeiou-multidomain/quarantine_redirect.lua", dockerfile)
        self.assertIn("/usr/local/share/kafeiou-multidomain/autoreply_handler.sieve", dockerfile)

        setup_sh = (ROOT / "setup.sh").read_text(encoding="utf-8")
        self.assertIn("del_rcpt", setup_sh)
        self.assertIn("rcpt_domain", setup_sh)
        self.assertIn("opendkim-genkey -b 2048 -r -s default", setup_sh)

    def test_multilanguage_docs_updated(self):
        for doc in (
            "README.md",
            "README.zh-TW.md",
            "README.zh-CN.md",
            "README.vi.md",
            "ARCHITECTURE.md",
            "ARCHITECTURE.zh-TW.md",
            "ARCHITECTURE.zh-CN.md",
            "ARCHITECTURE.vi.md",
            "RSPAMD.md",
            "RSPAMD.zh-TW.md",
            "RSPAMD.zh-CN.md",
            "RSPAMD.vi.md",
        ):
            txt = (ROOT / doc).read_text(encoding="utf-8")
            self.assertIn("maildomain", txt, f"Missing maildomain documentation in {doc}")


if __name__ == "__main__":
    unittest.main()
