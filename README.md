# Docker-MailServer-AD

🌐 **Language / 語言 / Ngôn ngữ**:  
[English](README.md) | [繁體中文](README.zh-TW.md) | [简体中文](README.zh-CN.md) | [Tiếng Việt](README.vi.md)

---

## 📌 Introduction
A full-featured Postfix Mail Server container with Active Directory (LDAP) backend authentication, Rspamd spam filtering, ClamAV antivirus, OpenDKIM signing, and Quota support.

- **GitHub Repository**: [https://github.com/kafeiou/docker-mailserver-ad](https://github.com/kafeiou/docker-mailserver-ad)
- **Online Config Generator**: [https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html](https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html)
- **System Architecture & Technical Guide**: [ARCHITECTURE.md](ARCHITECTURE.md) | [Online Interactive Guide](https://kafeiou.github.io/docker-mailserver-ad/architecture.html)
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
      - SPAM_EMAIL=spam@test.com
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

#### 🤖 How to Configure and Switch Ollama AI Models
To enable natural language leave requests or switch AI models (e.g. `qwen2.5:7b`, `qwen2.5:3b`, `qwen3.6:27b-q8_0`), adjust the following variables under `environment` in `docker-compose.yaml` (no image rebuild required):

| Environment Variable | Default | Description & Recommendations |
| :--- | :--- | :--- |
| `OLLAMA_HOST` | *(Unset)* | Ollama API endpoint (e.g. `http://10.192.130.184:11434`). Leaving empty disables AI. |
| `OLLAMA_MODEL` | *(Unset / Auto-detected)* | **Model to use** (e.g. `qwen3.8-200k:latest`, `qwen2.5:7b`). No hardcoded default; if empty, dynamically discovers running or installed models on Ollama server. |
| `OLLAMA_TIMEOUT` | `180` | Request timeout in seconds (default: 180s). Usually 3~5s on GPU; 180s recommended for CPU or 27B+ models. |

**Example configuration (`docker-compose.yaml`)**:
```yaml
    environment:
      - OLLAMA_HOST=http://10.192.130.184:11434
      - OLLAMA_MODEL=qwen3.8-200k:latest   # <-- Set desired model name here
      - OLLAMA_TIMEOUT=180                # Default 180s timeout protection
```
After saving, run `docker compose up -d` to immediately apply changes.

---

#### 📬 First-Login Welcome Email & AD Language Configuration (preferredLanguage)
When a user logs in via IMAP/POP3 for the first time, the system reads their Active Directory `preferredLanguage` attribute and automatically delivers a tailored welcome email (with server connection parameters and Outlook, Thunderbird, iOS, and Android setup guides).

**Active Directory `preferredLanguage` Attribute Mapping Table**:

| Target Language | Recommended Standard Value | Tolerant Supported Values (Case-Insensitive) | Template File |
| :--- | :--- | :--- | :--- |
| **Traditional Chinese** | `zh-TW` | `tw`, `zh-Hant`, `Hant`, `zh-HK` | `welcome.zh-TW.eml` |
| **Simplified Chinese** | `zh-CN` | `cn`, `zh-Hans`, `Hans`, `zh-SG` | `welcome.zh-CN.eml` |
| **English** | `en` | `en-US`, `en-GB`, `eng` | `welcome.en.eml` |
| **Vietnamese** | `vi` | `vi-VN`, `vn` | `welcome.vi.eml` |
| **French** | `fr` | `fr-FR`, `fra` | `welcome.fr.eml` |
| **German** | `de` | `de-DE`, `deu`, `ger` | `welcome.de.eml` |
| **Japanese** | `ja` | `ja-JP`, `jp`, `jpn` | `welcome.ja.eml` |
| **Spanish** | `es` | `es-ES`, `spa` | `welcome.es.eml` |
| **Unset / Empty / Other** | *(Blank)* or e.g. `ko` | Any unsupported language code | **Default English Fallback (`welcome.en.eml`)** |

> **💡 AD Administrator Setup Steps**:
> 1. Open Windows Server **Active Directory Users and Computers** (`dsa.msc`).
> 2. In the top menu, select **View** ➔ check **Advanced Features**.
> 3. Double-click the user ➔ switch to the **Attribute Editor** tab.
> 4. Locate the `preferredLanguage` attribute, click Edit, enter the desired code (e.g. `zh-TW`, `en`, or `ja`), and save.

---

#### 💾 Mailbox Quota Management & Customization Guide
This system **enables a 50GB storage quota by default** without requiring any environment variables. Postfix checks Dovecot Quota Policy on port 12340 in real time during the SMTP transaction, automatically rejecting deliveries when a mailbox is full.

1. **How to customize the default quota**:
   Directly mount or edit `/etc/dovecot/conf.d/90-quota.conf` (corresponding to host volume `mailserver_dovecot`):
   ```ini
   plugin {
     quota_rule = *:storage=100G  # Change 50G to your desired quota (e.g., 100G, 20G)
   }
   ```
   Save the file and run the following command on the host for immediate effect (no container restart required):
   ```bash
   docker exec -it mailserver doveadm reload
   ```

2. **How to inspect user storage usage and quota**:
   ```bash
   docker exec -it mailserver doveadm quota get -u william@smile.taipei
   ```
   The terminal will display the current storage consumed (KB), quota limit, and percentage used.

3. **95% Capacity Alert Mechanism**:
   When a user's mailbox usage exceeds **95%**, Dovecot triggers an immediate warning email deposited directly into the user's INBOX. A **90-day cooldown** prevents repeated notification flooding.

---

#### ↩️ Enterprise Two-Tier Message Recall Guide
This system **enables Message Recall out-of-the-box** using native Postfix/Dovecot mechanisms (**no LLM / Ollama required**) with automatic multi-language recall status reports:

1. **How Users Trigger Recall**:
   - **Microsoft Outlook Desktop**: Open the sent email in **Sent Items** and click the native **"Recall This Message"** button (supports `Recall:`, `收回:`, `撤回:`, `回收:`).
   - **Mobile / Webmail / Thunderbird / Any Client**: Open the email in **Sent Items**, click **Reply / Reply All**, prepend **`#recall`** to the subject line, and send.

2. **Two-Tier Architecture & Default Windows**:
   - **Layer 1 (Outbound Delay Buffer — Default `10` seconds)**: Authenticated outbound emails (Port 465/587) are briefly held in the Postfix Hold queue for 10 seconds. Recalling within this window **deletes the message before it ever leaves the server—even for external recipients (e.g., Gmail, customers)**.
   - **Layer 2 (Internal Mailbox Force-Expunge — Default `2` hours)**: Once delivered to internal domain mailboxes, messages can still be forcibly expunged within 2 hours (**regardless of whether they are read or unread**). External recall notices are silently intercepted so external parties never receive awkward recall emails.

3. **How to Customize Timing or Disable (Hot-Reload, No Container Restart)**:
   Edit `/etc/dovecot/recall.env` (persisted in the `mailserver_dovecot` volume):
   ```bash
   docker exec -it mailserver vi /etc/dovecot/recall.env
   ```
   ```env
   ENABLE_RECALL="yes"       # Set to "no" to completely disable recall and outbound delay
   RECALL_DELAY_SECONDS=10   # Layer 1 outbound buffer in seconds (set to 0 for zero delay)
   RECALL_MAX_HOURS=2        # Layer 2 internal mailbox recall window in hours
   ```
   The background daemon (`delayed_queue_daemon.py`) automatically monitors and applies changes in real time.

---

### Option 3: Docker CLI Command

1. Create named volumes:
```bash
docker volume create mailserver_vmail
docker volume create mailserver_postfix
docker volume create mailserver_dovecot
docker volume create mailserver_welcome
docker volume create mailserver_log
docker volume create mailserver_opendkim
docker volume create mailserver_rspamd_conf
docker volume create mailserver_rspamd_var
```

2. Run the container:
```bash
docker run --name mailserver \
  -v /etc/letsencrypt:/etc/letsencrypt \
  -v mailserver_vmail:/home/vmail \
  -v mailserver_opendkim:/etc/opendkim \
  -v mailserver_postfix:/etc/postfix \
  -v mailserver_dovecot:/etc/dovecot \
  -v mailserver_welcome:/etc/dovecot/welcome_templates \
  -v mailserver_rspamd_conf:/etc/rspamd \
  -v mailserver_rspamd_var:/var/lib/rspamd \
  -v mailserver_log:/var/log \
  -p 25:25 -p 110:110 -p 143:143 -p 465:465 -p 587:587 -p 993:993 -p 995:995 -p 4190:4190 -p 11334:11334 \
  -e DOMAIN_NAME="test.com" \
  -e HOST_NAME="mail.test.com" \
  -e HOST_IP="192.168.1.1" \
  -e SEARCH_BASE="DC=test,DC=com" \
  -e BIND_DN="CN=ldap,CN=Users,DC=test,DC=com" \
  -e BIND_PW='your_bind_dn_password' \
  -e TZ="Asia/Taipei" \
  -e SPAM_EMAIL="spam@test.com" \
  -e OLLAMA_HOST="http://192.168.1.100:11434" \
  -e OLLAMA_MODEL="qwen2.5:7b" \
  -e OLLAMA_TIMEOUT="180" \
  -d --restart always --net=host \
  kafeiou/docker-mailserver-ad:latest
```

---

## 🛡️ Rspamd Security & Web Management Guide
For detailed instructions on Rspamd spam filtering, Web UI management (`http://<IP>:11334`, default password: `kafeiou.pw`), Zero-Bounce Quarantine (`SPAM_EMAIL` false-positive rescue), online whitelist/blacklist maps, deep archive inspection, and inbound duplicate email deduplication (`dedup.lua`), please refer to the dedicated **[Rspamd Security Guide (RSPAMD.md)](RSPAMD.md)**.

---

## 🏛️ In-Depth Architecture & Maintenance Guide
For deeper understanding of Active Directory integration details, mail security pipeline flowcharts, and DKIM/Let's Encrypt setup, please refer to the **[System Architecture Guide (ARCHITECTURE.md)](ARCHITECTURE.md)**:
- **Active Directory LDAP Rules**: Account lowercase rule, `mail` attribute, `ALIASES` group, `local_only` restrictions.
- **Mail Security Pipeline**: Postfix + Rspamd + ClamAV + OpenDKIM milter inspection flow.
- **SSL/TLS Certificates**: Out-of-the-box self-signed generator (`make_fake_cert.sh`) & Host Certbot DNS-01 renewal guide.
- **DKIM & SPF Setup**: OpenDKIM activation, `getOpenDKIM.sh` multi-domain key generation, DNS TXT templates.
- **Troubleshooting & Tuning**: Service diagnostics, fail2ban integration, performance caching.

---

## 🛠️ Build Image Locally
```bash
git clone https://github.com/kafeiou/docker-mailserver-ad.git
cd docker-mailserver-ad
docker build -t kafeiou/docker-mailserver-ad:latest --no-cache .
```
