# 🚀 Standalone Deployment Guide: MailServer + LLDAP (No Active Directory Required)

🌐 **Language / 語言 / Ngôn ngữ**:  
[English](README.md) | [繁體中文](README.zh-TW.md) | [简体中文](README.zh-CN.md) | [Tiếng Việt](README.vi.md)

> 🔙 Back to Main Documentation: [../README.md](../README.md)

---

## 📌 Who Is This For?
If you **do not have a Microsoft Active Directory (AD) / Domain Controller** but want a turnkey enterprise mail server with **Postfix + Dovecot + Rspamd + ClamAV + Message Recall + Quota Management**, deploy this standalone folder.

It pairs `mailserver` with **[LLDAP](https://github.com/lldap/lldap)** (~20MB RAM, built-in SQLite & modern Web UI), pre-wired via a single `.env` file so you can create and manage email accounts and passwords directly from your browser.

---

## ⚡ Quick Start

### 1. Create and Edit `.env`
```bash
cd standalone-ldap
cp .env.example .env
vi .env
```

Update the key fields in `.env` (changes apply automatically to both `lldap` and `mailserver`—no need to edit `docker-compose.yml`):

| Variable | Description | Example |
| :--- | :--- | :--- |
| `DOMAIN_NAME` / `HOST_NAME` | Your mail domain and FQDN | `example.com` / `mail.example.com` |
| `LDAP_BASE_DN` | Base DN matching your domain | `dc=example,dc=com` |
| `LDAP_ADMIN_PASSWORD` | Admin password for LLDAP Web UI & LDAP bind | `YourStrongPass123!` |
| `SPAM_EMAIL` | Quarantine mailbox address | `spam@example.com` |
| `LLDAP_JWT_SECRET` / `LLDAP_KEY_SEED` | Random 32+ char secrets (do not change after init) | *(random string)* |

### 2. Launch the Stack
```bash
docker compose up -d
```

### 3. Create Mail Accounts via Web UI
1. Open your browser to `http://<SERVER_IP>:17170`.
2. Log in with the admin account:
   - **Username**: `admin` (or your `LDAP_ADMIN_USER`)
   - **Password**: Your `LDAP_ADMIN_PASSWORD`
3. Click **"Users"** ➔ **"Create a user"**:
   - **User ID (`uid`)**: Pure lowercase username (e.g. `john`, without `@domain`; used for IMAP/POP3/SMTP login).
   - **Email (`mail`)**: Full email address (e.g. `john@example.com`).
   - **Password**: User's mailbox password.
4. **Create the Quarantine Account**: Make sure to also create the account matching `SPAM_EMAIL` (e.g. `User ID = spam`, `Email = spam@example.com`) for Rspamd zero-bounce quarantine.

---

## 🛠️ Optional Advanced Attributes (LLDAP User Schema)
You can add custom string attributes under **"User Schema"** in the LLDAP Web UI to unlock advanced features:

- **Localized Welcome Email**: Add `preferredLanguage` (e.g. `en`, `zh-TW`, `zh-CN`, `vi`, `ja`).
- **Internal-Only Mail Restriction**: Add `description` and set it to `local_only` for restricted accounts.

---

## 🔒 Security Notes
- **Local-Only LDAP Port 389**: `docker-compose.yml` binds LDAP strictly to `127.0.0.1:389:3890` so port 389 is never exposed to the public internet—only accessible locally by `mailserver` via `HOST_IP=127.0.0.1`.
- **Protect Web UI (Port 17170)**: Restrict port `17170` to LAN/VPN via firewall or place it behind an HTTPS reverse proxy (Nginx / Caddy) in production.

---

## 🔐 Optional: LDAPS (Port 636 TLS) Edition
To test or run **LDAPS (Port 636)** with `ENABLE_LDAPS=true` (also exposing `636:6360` for LAN testing):
```bash
docker compose -f docker-compose.ldaps.yml up -d
```
- Shares `/etc/letsencrypt/live/${HOST_NAME}/` between LLDAP and MailServer: auto-generates a self-signed SHA-256 certificate if absent, and seamlessly adopts your real Let's Encrypt certificate whenever you issue one.
- Uses isolated `mailserver_ldaps_*` volumes so it never conflicts with the standard Port 389 stack.
