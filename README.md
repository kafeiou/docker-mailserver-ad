# Docker-MailServer-AD

🌐 **Language / 語言 / Ngôn ngữ**:  
[English](README.md) | [繁體中文](README.zh-TW.md) | [简体中文](README.zh-CN.md) | [Tiếng Việt](README.vi.md)

---

## 📌 Introduction
A full-featured Postfix Mail Server container with Active Directory (LDAP) backend authentication, Rspamd spam filtering, ClamAV antivirus, OpenDKIM signing, and Quota support.

- **GitHub Repository**: [https://github.com/kafeiou/docker-mailserver-ad](https://github.com/kafeiou/docker-mailserver-ad)
- **Online Config Generator**: [https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html](https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html)
- **System Architecture & Technical Guide**: [ARCHITECTURE.md](ARCHITECTURE.md) | [Online Interactive Guide](https://kafeiou.github.io/docker-mailserver-ad/architecture.html)
- **Rspamd Security & Web Management Guide**: [RSPAMD.md](RSPAMD.md) | [Online Interactive Guide](https://kafeiou.github.io/docker-mailserver-ad/rspamd.html)
- **Standalone Mode (No AD / Built-in LLDAP Web UI)**: [standalone-ldap/README.md](standalone-ldap/README.md)

---

## 🚀 Key Features
- **Independent Account & Email**: Login account name must be the pure username/employee ID (`sAMAccountName` / `uid`, e.g., account: `520001`, email: `william@smile.taipei`). Logging in with `@domain` or email address is strictly prohibited.
- **Active Directory / OpenLDAP Auth**: Defaults to standard Port 389, with optional `ENABLE_LDAPS=true` for Port 636 LDAPS TLS encryption. Compatible with Windows Server 2008R2~2025, NethServer 8+, Synology AD, and OpenLDAP. If you don't have a Microsoft Active Directory server, we recommend installing **[NethServer 8+](https://www.nethserver.org/)** as an open-source replacement (or using [standalone-ldap/](standalone-ldap/README.md)).
- **Postfix Mail Transfer Agent (MTA)**.
- **Dovecot IMAP / POP3 / LMTP Server**.
- **Email-Driven Smart Auto-Reply & Vacation Responder**: Sieve-powered automatic replies triggered via traditional email commands or local Ollama LLM natural language phrasing (4 languages: zh-TW, zh-CN, vi, en) without requiring a Webmail GUI.
- **OpenDKIM**: Email signature verification & signing.
- **Rspamd**: High-performance spam filter with Web UI.
- **ClamAV**: Antivirus scanner integration.
- **Mailbox Quota**: Dovecot quota management enabled by default at 50GB (automatic 95% threshold alert, configurable).
- **First-Login Localized Welcome Email**: When a new user logs in via IMAP/POP3 for the first time (Outlook, Thunderbird, iOS, Android), the server automatically detects their native language from AD's `preferredLanguage` attribute (supports zh-TW, zh-CN, en, vi, fr, de, ja, es, with en fallback) and deposits a personalized setup guide with dynamic quota details into their INBOX.

---

## 🔌 Supported Protocols & Ports

| Protocol | Port | Encryption |
| :--- | :--- | :--- |
| **SMTP** | `25` | Plain / STARTTLS |
| **SMTPS** | `465` | SSL/TLS |
| **Submission** | `587` | STARTTLS |
| **POP3** | `110` | Plain / STARTTLS |
| **POP3S** | `995` | SSL/TLS |
| **IMAP** | `143` | Plain / STARTTLS |
| **IMAPS** | `993` | SSL/TLS |
| **ManageSieve** | `4190` | TLS |
| **Rspamd Web UI** | `11334` | HTTP (Proxy recommended) |

---

## ⚙️ Quick Start

### Option 1: Online Generator (Recommended)
Visit the [Online Config Generator](https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html) to interactively generate your `docker-compose.yaml` or `docker run` command with a single click.

---

### Option 2: Docker Compose (`docker-compose.yaml`)

1. Create a `docker-compose.yaml` file:

```yaml
version: '3.8'

services:
  mailserver:
    image: kafeiou/docker-mailserver-ad:latest
    container_name: mailserver
    restart: always
    network_mode: host
    environment:
      - DOMAIN_NAME=test.com
      - HOST_NAME=mail.test.com
      - HOST_IP=192.168.1.1
      - SEARCH_BASE=DC=test,DC=com
      - BIND_DN=CN=ldap,CN=Users,DC=test,DC=com
      - BIND_PW='your_bind_dn_password'
      - TZ=Asia/Taipei
      # - ALIASES=OU=aliases,DC=test,DC=com
      # - MY_NETWORKS=192.168.1.0/24
      # - OLLAMA_HOST=http://192.168.1.100:11434  # LAN GPU Ollama server for natural language leave
      # - OLLAMA_MODEL=qwen2.5:7b
      # - OLLAMA_TIMEOUT=180
    volumes:
      - /etc/letsencrypt:/etc/letsencrypt
      - mailserver_vmail:/home/vmail
      - mailserver_opendkim:/etc/opendkim
      - mailserver_postfix:/etc/postfix
      - mailserver_dovecot:/etc/dovecot
      - mailserver_welcome:/etc/dovecot/welcome_templates
      - mailserver_rspamd_conf:/etc/rspamd
      - mailserver_rspamd_var:/var/lib/rspamd
      - mailserver_log:/var/log

volumes:
  mailserver_vmail:
  mailserver_opendkim:
  mailserver_postfix:
  mailserver_dovecot:
  mailserver_welcome:
  mailserver_rspamd_conf:
  mailserver_rspamd_var:
  mailserver_log:
```

2. Start the service:
```bash
docker compose up -d
```

---

## 👤 Built-in Local Accounts (`postmaster` / `spam`) & `localuser` CLI

Two local system mailboxes are **automatically created on first startup** (independent of AD/LDAP — you no longer need to create a `spam` account in AD/LDAP):
- **`postmaster@test.com`**: System mailbox (`abuse@` and `mailer-daemon@` forward here automatically, plus monthly `bzip2`-compressed `maillog` & `secure` archives emailed on the 2nd of every month).
- **`spam@test.com`**: Dedicated Rspamd quarantine mailbox.

### Retrieve Initial Random Passwords
Random 16-character passwords are generated **once** on first boot and printed only to container logs (never stored in plaintext on disk):
```bash
docker logs mailserver | grep -A 8 "INITIAL BUILT-IN LOCAL ACCOUNTS"
```

### Manage Local Accounts (`localuser`)
Login usernames are **decoupled** from email addresses (matching AD `sAMAccountName` vs `mail`, e.g. login `postmaster` -> `postmaster@test.com`, login `spam` -> `spam@test.com`):
```bash
# Change password by login username (also works if initial logs were cleared)
docker exec -it mailserver localuser passwd postmaster
docker exec -it mailserver localuser passwd spam

# Add an extra local account with independent login username & email
docker exec -it mailserver localuser add sysadmin billing@test.com

# List or remove custom local accounts (built-in postmaster/spam are protected from deletion)
docker exec -it mailserver localuser list
docker exec -it mailserver localuser del sysadmin
```
> 💡 **Pure Local Mode (No LDAP)**: Leave `HOST_IP` empty to automatically disable LDAP lookups in Postfix/Dovecot and run purely on local accounts managed by `localuser`.

---

## 🌐 Multi-Domain Management (`maildomain` CLI)

Need to host multiple mail domains on the same server? All domains share the primary mail hostname (`HOST_NAME`) and its single TLS certificate (zero SNI overhead), while each secondary domain gets its own **2048-bit OpenDKIM / Rspamd key**, **`postmaster_<domain>`** (`postmaster@` + `abuse@`), and **`spam_<domain>`** (`spam@` per-domain quarantine mailbox):

```bash
# List all hosted domains (automatically adopts legacy single-domain PRIMARY setup)
docker exec -it mailserver maildomain list

# Add a secondary domain (configures Postfix, OpenDKIM, Rspamd, postmaster/spam & prints DNS records)
docker exec -it mailserver maildomain add test2.com

# Print copy-paste DNS records (MX, SPF, DKIM TXT, DMARC) for the primary domain or any secondary domain
docker exec -it mailserver maildomain dkim
docker exec -it mailserver maildomain dkim test2.com

# Audit local config & live DNS records (MX / SPF / DKIM)
docker exec -it mailserver maildomain check

# Remove a secondary domain (preserves /home/vmail mail files; PRIMARY domain is protected)
docker exec -it mailserver maildomain del test2.com
```

---

## 🛠️ Build Image Locally
```bash
git clone https://github.com/kafeiou/docker-mailserver-ad.git
cd docker-mailserver-ad
docker build -t kafeiou/docker-mailserver-ad:latest --no-cache .
```
