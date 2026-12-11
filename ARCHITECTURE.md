# System Architecture & Technical Operations Guide

🌐 **Language / 語言 / Ngôn ngữ**:  
[English](ARCHITECTURE.md) | [繁體中文](ARCHITECTURE.zh-TW.md) | [简体中文](ARCHITECTURE.zh-CN.md) | [Tiếng Việt](ARCHITECTURE.vi.md)

---

## 📌 Introduction
This document provides an in-depth technical overview of the **docker-mailserver-ad** container architecture. It explains how Postfix, Dovecot, Active Directory (LDAP), Rspamd, ClamAV, OpenDKIM, and SSL/TLS certificates interact.

- **Main README**: [README.md](README.md)
- **Online Config Generator**: [https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html](https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html)
- **Online Interactive Architecture Viewer**: [https://kafeiou.github.io/docker-mailserver-ad/architecture.html](https://kafeiou.github.io/docker-mailserver-ad/architecture.html)

---

## 🏛️ 1. Overall Architecture & Active Directory / LDAP Integration Model
 
The container integrates **Postfix** (MTA) and **Dovecot** (IMAP/POP3) with **Microsoft Active Directory** or **OpenLDAP**. It connects via standard Port 389 by default, and supports switching to Port 636 (LDAPS TLS encryption) via `ENABLE_LDAPS=true`.

```mermaid
graph TD
    RemoteMTA["Remote Mail Server (Remote MTA)"] -->|"SMTP :25 (Server-to-Server Relay)"| Postfix["Postfix MTA"]
    Client["Email Client (Client / MUA)"] -->|"SMTPS/Submission :465/:587 (Authenticated Submission)"| Postfix
    Client -->|"IMAP/POP3 :993/:995 (Mail Retrieval)"| Dovecot["Dovecot IMAP/POP3"]
    
    subgraph AD_DC ["Windows Active Directory / OpenLDAP"]
        AD[("AD / LDAP Service :389 / :636")]
    end

    Postfix -->|ldap-users.cf: Verify Recipient & Local Mailbox| AD
    Postfix -->|ldap-aliases.cf: Resolve Group Aliases| AD
    Postfix -->|ldap-local_only.cf: Check Domain Restriction| AD
    Dovecot -->|dovecot-ldap.conf.ext: Authenticate & Lookup Mailbox| AD
    Dovecot -->|Maildir Storage / Quota Enforcement| VMail[("Storage /home/vmail")]
```

### 📋 Active Directory (AD) / OpenLDAP Field Specification & Auth Policy
1. **Login Authentication Restricted to Pure Username (`sAMAccountName` / `uid`)**:
   - When configuring mail clients (Outlook, Thunderbird, mobile devices), **the username field must be the pure account/employee ID** (`sAMAccountName` or `uid`, e.g. `520001` or `john`, in lowercase). **Logging in with `@domain` or email address is strictly prohibited**.
2. **Email Address (`mail` attribute)**:
   - Enter the full email address (e.g. `john@smile.taipei`) in the `mail` attribute.
   - Login account and email address are completely independent. Incoming messages are routed via the `mail` attribute to `/home/vmail/john@smile.taipei`.
3. **Group Aliases (`ALIASES`)**:
   - Create an AD Group, set its `mail` attribute to the desired alias (e.g., `sales@example.com`), and add recipient user accounts as members of this group.
4. **Local Domain Only Restriction (`local_only`)**:
   - Set the `description` attribute of an AD User or Group to `local_only`.
   - Postfix will block this account/group from sending or receiving external emails, allowing only internal domain communication.

---

## 🛡️ 2. Mail Filtering & Security Pipeline (Postfix + Rspamd + ClamAV + OpenDKIM)

Every incoming and outgoing email traverses a milter filtering pipeline managed by Postfix:

```mermaid
sequenceDiagram
    participant Sender as External Sender / Client
    participant Postfix as Postfix SMTP
    participant Rspamd as Rspamd Spam Filter (:11334)
    participant ClamAV as ClamAV Antivirus (:3310)
    participant DKIM as OpenDKIM Signing (:8891)
    participant Dovecot as Dovecot LDA / LMTP (:home/vmail)

    Sender->>Postfix: Send Email (SMTP)
    Postfix->>Rspamd: Milter Stream Inspection
    Rspamd->>ClamAV: Scan Attachments for Malware
    ClamAV-->>Rspamd: Scan Result (Clean / Infected)
    Rspamd->>Rspamd: SPF, DMARC, Heuristics, Neural Rules Scoring
    alt Spam Detected (Action: Reject or Quarantine)
        Rspamd-->>Postfix: Tag Header / Redirect to SPAM_EMAIL
    else Clean Email
        Rspamd-->>Postfix: Pass Message
        Postfix->>DKIM: Inspect / Sign DKIM Signature (Port 8891)
        DKIM-->>Postfix: Return Signed Header
        Postfix->>Dovecot: Deliver via LMTP to /home/vmail (Quota Checked)
    end
```

### 🔧 Rspamd Web UI & Password Configuration
- **Web UI URL**: `http://<host-ip>:11334`
- **Default Password**: `kafeiou.pw`
- **Generate Encrypted Password**:
  ```bash
  docker exec -it mailserver rspamadm pw --encrypt -p <your_new_password>
  ```
  Paste the output hash into `/etc/rspamd/local.d/worker-controller.inc`.
- **Spam Redirection (`SPAM_EMAIL`)**:
  When `SPAM_EMAIL` is configured, emails classified as spam with quarantine action will be automatically redirected to the specified mailbox (e.g., `spam@example.com`).
- **Comprehensive Rspamd Guide**:
  For detailed instructions on whitelist/blacklist maps, regex keywords, dangerous extensions, and false-positive rescue, refer to **[Rspamd Security Guide (RSPAMD.md)](RSPAMD.md)**.

---

## 🔐 3. SSL/TLS Certificate Architecture & Let's Encrypt Management

The container is designed to be **out-of-the-box ready** while supporting seamless enterprise Let's Encrypt certificate renewal.

```mermaid
graph TD
    subgraph SG1 ["Container Startup (setup.sh)"]
        A{"Check /etc/letsencrypt/live/HOST_NAME/fullchain.pem"}
        A -->|Not Found| B["Execute /make_fake_cert.sh"]
        B --> C["Generate Self-Signed Fake Certificate"]
        C --> D["Postfix & Dovecot SSL Services Start Immediately"]
        A -->|Found| E["Directly Load Official Let's Encrypt Certificate"]
        E --> D
    end

    subgraph SG2 ["Host Maintenance (Production SSL via DNS-01)"]
        F["Administrator runs Certbot DNS-01 on Host"] --> G["Obtain Real Wildcard / SAN Certificate"]
        G --> H["Store in Host /etc/letsencrypt"]
        H -->|Volume Mapping| I["Container Accesses Updated Certificate"]
        I --> J["Reload Services inside Container"]
    end
```

### 🚀 Zero-Configuration Startup (`make_fake_cert.sh`)
- When the container starts for the first time, if `/etc/letsencrypt/live/${HOST_NAME}/fullchain.pem` is not present, `setup.sh` automatically invokes `/make_fake_cert.sh ${HOST_NAME}`.
- This creates a self-signed certificate structure matching Let's Encrypt's layout (`cert.pem`, `privkey.pem`, `chain.pem`, `fullchain.pem`), allowing Postfix and Dovecot TLS listeners (Ports 465, 587, 993, 995) to start immediately without crashing.

### 🌐 Updating to Official Let's Encrypt Certificate (DNS-01 Challenge)
Because email servers typically do not run HTTP on Port 80, the **DNS-01 Challenge** via Certbot on the Docker Host is strongly recommended:

1. **Install Certbot on Docker Host**:
   ```bash
   sudo apt install certbot  # Ubuntu/Debian
   # or sudo dnf install certbot  # RHEL/Rocky Linux
   ```

2. **Issue Certificate via DNS Challenge**:
   ```bash
   sudo certbot certonly --manual --preferred-challenges dns -d mail.example.com -d example.com
   ```
   Follow the prompt to add the `_acme-challenge` TXT record in your DNS provider.

3. **Reload Container SSL Services**:
   Once the certificates are placed in the host's `/etc/letsencrypt/live/mail.example.com/`, reload the container services:
   ```bash
   docker exec -it mailserver postfix reload
   docker exec -it mailserver dovecot reload
   ```

---

## 🔑 4. DKIM & SPF Configuration Manual

### 1. Enable OpenDKIM in Container
1. Enter the container:
   ```bash
   docker exec -it mailserver bash
   ```
2. Uncomment the milter configuration in `/etc/postfix/main.cf`:
   ```text
   smtpd_milters = inet:127.0.0.1:8891
   non_smtpd_milters = $smtpd_milters
   milter_default_action = accept
   ```
3. Reload Postfix:
   ```bash
   postfix reload
   ```

### 2. Multi-Domain DKIM Generation (`/getOpenDKIM.sh`)
1. Edit `/getOpenDKIM.sh` and list your domains:
   ```bash
   domains=( 
     'example.com'
     'example2.com'
   )
   ```
2. Run the script:
   ```bash
   /getOpenDKIM.sh
   ```
3. The generated public keys will be located in `/etc/opendkim/keys/<domain>/default.txt`.

### 3. Public DNS Records Configuration
Configure the following records in your DNS provider:

#### A. SPF Record (TXT Record on apex `@` or domain)
```text
Type:  TXT
Host:  @ (or example.com)
Value: v=spf1 ip4:<YOUR_SERVER_PUBLIC_IP> mx ~all
```

#### B. DKIM Record (TXT Record)
```text
Type:  TXT
Host:  default._domainkey
Value: v=DKIM1; k=rsa; p=<PUBLIC_KEY_STRING_FROM_default.txt>
```

#### C. DMARC Record (TXT Record)
```text
Type:  TXT
Host:  _dmarc
Value: v=DMARC1; p=quarantine; rua=mailto:postmaster@example.com
```

---

## 🤖 5. Email-Driven Auto-Reply & Vacation Responder (Sieve & LMTP)

For environments without a Webmail GUI, the system provides a smart **Email-Driven Auto-Reply / Vacation** mechanism powered by Postfix LMTP, Dovecot Pigeonhole Sieve, and Sieve Extprograms.

```mermaid
graph TD
    User["User (Send to self: From == To)"] -->|"# tag or oral keywords (4 languages)"| Postfix["Postfix MTA"]
    Postfix -->|"LMTP Delivery"| Dovecot["Dovecot LMTP + Sieve Engine"]
    
    Dovecot -->|"autoreply_handler.sieve"| Handler["handle_autoreply.py"]
    Handler --> CheckOllama{"OLLAMA_HOST Configured & Healthy?"}
    
    CheckOllama -->|"Yes"| Ollama["Ollama Local GPU Server (JSON NLU)"]
    CheckOllama -->|"No / Timeout"| FallbackRegex["Legacy Regex Parser (#)"]
    
    Ollama --> ResultCheck{"Parsed Result"}
    ResultCheck -->|"action: disable"| DoDisable["Clear Sieve & Send Disabled Notice"]
    ResultCheck -->|"start & end dates"| ApplyConfig["Generate dovecot.sieve & config.json"]
    ResultCheck -->|"unclear dates"| NotifyUnclear["Send Unclear Dates Notice"]
    
    FallbackRegex --> ApplyConfig
    ApplyConfig --> Sievec["sievec Compile (.svbin)"]
    Sievec --> SendSuccess["Send Confirmation Notification Email"]

    RemoteSender["External Sender"] -->|"Send Email"| Postfix
    Postfix -->|"LMTP Delivery"| Dovecot
    Dovecot -->|"Check dovecot.sieve & 15s Delay"| CheckDate{"Within Active Date Range?"}
    CheckDate -->|"Yes (<= 1 reply per 24h)"| AutoReply["Send Standard Non-AI Response"]
    CheckDate -->|"No"| Inbox["Deliver to Maildir Inbox"]
```

### 📩 How Users Enable / Disable Auto-Reply

Users simply send an email **to themselves (From == To)** from any desktop/mobile email client:

#### 0. 🤖 Local Ollama AI Natural Language Leave Mode (LAN GPU Server, 4 Languages)
When `OLLAMA_HOST` is configured (e.g. `http://192.168.1.100:11434`), users can naturally phrase their out-of-office intentions without memorizing commands:
- **English**: Subject `Out of office until next Monday` or `Tomorrow on leave`
- **Traditional Chinese**: Subject `我下週三到五休假去日本` or `明天下午請假去看牙醫`
- **Simplified Chinese**: Subject `我下周一到周三出差北京` or `明天请假一天`
- **Vietnamese**: Subject `Tôi xin nghỉ phép từ thứ 4 đến thứ 6 tuần sau` or `Ngày mai tôi đi công tác`
- **Oral Cancellation**: Simply send an email saying `Cancel out of office`, `我銷假了`, or `Tôi đã đi làm lại` to immediately disable the auto-responder!
- **Zero AI Hallucination**: AI is strictly limited to extracting date intervals and intent. Outbound reply bodies always use standardized, enterprise-compliant templates (or user's explicitly provided email body).
- **Graceful Fallback**: If the GPU host is offline or times out (default 5s), it seamlessly falls back to legacy `#` regex matching.

##### ⚙️ How to Switch Ollama Models & Tune Environment Variables
You can switch the LLM used by Ollama at any time (e.g. `qwen2.5:7b`, `qwen2.5:3b`, or `qwen3.6:27b-q8_0`) by setting the following environment variables in `docker-compose.yaml` or Docker run commands:

| Environment Variable | Default | Description |
| :--- | :--- | :--- |
| `OLLAMA_HOST` | *(Unset)* | Ollama API endpoint (e.g. `http://10.192.130.184:11434`) |
| `OLLAMA_MODEL` | *(Unset / Auto-detected)* | **Model to use** (e.g. `qwen3.8-200k:latest`, `qwen2.5:7b`). No hardcoded default; if empty, dynamically discovers running or installed models on Ollama server. |
| `OLLAMA_TIMEOUT` | `180` | Request timeout in seconds (default: 180s). Provides ample time even for pure CPU inference or 27B+ models. |

* **Model Recommendations**:
  * **GPU Top Recommendation `qwen3.8-200k:latest` or `qwen2.5:7b`**: Full GPU acceleration, ~1~3s inference with exceptional 4-language extraction.
  * **Lightweight Alternative `qwen2.5:3b`**: ~1.9 GB. Ideal for pure CPU or low-resource hosts (1~2s response).
  * **Large Models & CPU Inference**: The default 180s timeout ensures models like 27B running on pure CPU have enough time to complete inference.

**Example configuration (`docker-compose.yaml`)**:
```yaml
    environment:
      - OLLAMA_HOST=http://10.192.130.184:11434
      - OLLAMA_MODEL=qwen3.8-200k:latest   # <-- Set desired model name here
      - OLLAMA_TIMEOUT=180                # Default 180s timeout protection
```
After saving, run `docker compose up -d` to immediately apply changes (no image rebuild required).

#### 1. Enable with Date Range (Legacy `#` Command, Timezone: UTC+8 / Asia/Taipei)
- **To**: `your_email@example.com`
- **Subject**: `#autoreply 2026-08-25 ~ 2026-08-30 Out of Office / Vacation`
- **Body**: Fill in your custom out-of-office message, delegate contact info, or emergency phone numbers.
- *System automatically activates on 2026-08-25 00:00:00 and expires on 2026-08-30 23:59:59 (UTC+8).*

- **Subject**: `#autoreply on Out of Office`
- **Body**: Custom message.

#### 3. Disable / Cancel Immediately
- **Subject**: `#autoreply off` (or `#autoreply cancel`)

#### 4. Instant Confirmation & Anti-Loop Protection
- The system automatically sends a **Confirmation Email** back to the user upon activation/deactivation.
- **Anti-Loop (`:days 1`)**: The same external sender will receive at most ONE auto-reply every 24 hours, preventing email storm loops.

---

## ⚡ 6. Performance Tuning, Troubleshooting & Fail2ban

### 1. Fail2ban & Real Client IP
To ensure fail2ban on the host can read real client IPs from `/var/log/maillog` for automated IP banning, running with **`--net=host`** (or `network_mode: host` in Compose) is strongly recommended.

### 2. Performance Tuning
Key configuration files inside the container:
- `/etc/dovecot/conf.d/10-auth.conf`:
  ```text
  auth_cache_size = 256M
  auth_cache_verify_password_with_worker = yes
  auth_cache_ttl = 3600s
  ```
- `/etc/dovecot/conf.d/10-master.conf`:
  ```text
  default_vsz_limit = 256M
  ```
- `/etc/dovecot/conf.d/90-quota.conf`: Adjust default mailbox quota rules.

### 3. Service Health Check & Diagnostics
```bash
# Check all supervisor managed services
docker exec -it mailserver supervisorctl status

# Test local listening ports
docker exec -it mailserver telnet localhost 25    # Postfix SMTP
docker exec -it mailserver telnet localhost 143   # Dovecot IMAP
docker exec -it mailserver telnet localhost 8891  # OpenDKIM
docker exec -it mailserver telnet localhost 11334 # Rspamd
docker exec -it mailserver telnet localhost 12340 # Quota Service
```

---

## 📬 7. Enterprise Two-Tier Message Recall System

This system features an enterprise two-tier message recall mechanism (**native Postfix/Dovecot implementation — no LLM / Ollama required**) natively compatible with Microsoft Outlook's "Recall This Message" and mobile `#recall` reply commands, resolving traditional IMAP limitations and recipient curiosity issues.

### 🔄 System Architecture Flowchart

```mermaid
flowchart TD
    subgraph Client ["Sender Client"]
        A1["Outlook (PC) sends email"]
        A2["Mobile / Webmail sends email"]
    end

    subgraph Layer1 ["Layer 1: Postfix Delay Buffer"]
        B["Postfix Submission / SMTPS (:587 / :465)"]
        C["Immediate 250 OK (zero latency experience)"]
        D["Enter Hold Queue (default HOLD for 10s)"]
        E{"Recall received<br/>within 10 seconds?"}
        F["Background Daemon<br/>delayed_queue_daemon.py"]
        G["postsuper -d (Killed in queue)"]
        H["postsuper -H (Released for delivery)"]
    end

    subgraph Layer2 ["Layer 2: Dovecot Sieve Forced Mailbox Expunge"]
        I["Recipient Mailbox (Same Domain)"]
        J["Sieve Global Filter<br/>(autoreply_handler.sieve / 90-recall.sieve)"]
        K{"Trigger matched?<br/>1. Outlook native recall<br/>2. Subject #recall"}
        L["Sieve Pipe Script<br/>handle_recall.py"]
        M{"Time limit check<br/>Age <= 2 hours?"}
        N["doveadm expunge<br/>Forced expunge (Read / Unread)"]
        O["Reject recall (Expired)"]
        P["Silent discard<br/>Recipient is undisturbed"]
    end

    subgraph Report ["Status Report"]
        Q["Generate 4-Language Report<br/>(zh-TW / zh-CN / en / vi)"]
        R["Send report to original sender"]
    end

    A1 --> B
    A2 --> B
    B --> C
    B --> D
    D --> F
    F --> E
    E -- "Yes (within 10s)" --> G
    G --> Q
    E -- "No (after 10s)" --> H
    H --> I

    %% Recall trigger flow
    S1["Sender initiates recall:<br/>1. Outlook 'Recall This Message'<br/>2. Sent Items reply with #recall"]
    S1 --> J
    J --> K
    K -- "Yes" --> L
    L --> M
    M -- "Within limit (<= 2h)" --> N
    M -- "Expired (> 2h)" --> O
    N --> P
    O --> P
    N --> Q
    O --> Q
    Q --> R
```

### 🎯 Core Operating Principles

1. **Layer 1: Outgoing Delay Buffer**:
   - Outgoing authenticated mail via Port 587 (Submission) or Port 465 (SMTPS) immediately returns `250 OK: queued` to the client, while placing the message in the Postfix Hold queue for `RECALL_DELAY_SECONDS` (default: 10 seconds).
   - If recalled within 10s, the system runs `postsuper -d` to kill the message in the queue; neither internal nor external recipients receive it.
   - If 10s elapses without recall, `delayed_queue_daemon.py` runs `postsuper -H` to release and deliver the message.
   - **Zero Delay Bypass**: Setting `RECALL_DELAY_SECONDS=0` bypasses the Hold queue completely, delivering outbound messages instantly.

2. **Layer 2: Same-Domain Mailbox Forced Expunge**:
   - For messages already delivered to same-domain mailboxes, if recalled within `RECALL_MAX_HOURS` (default: 2 hours), the system invokes `doveadm expunge` by Message-ID.
   - **Forced Deletion**: Regardless of whether the recipient has read the email (`SEEN` flag) or not, the message is physically expunged.
   - **Silent Suppression**: Outlook recall notices (`Recall:` emails) are discarded (`discard`), keeping recipients undisturbed.
   - **Expiration Protection**: Recalls past 2 hours are rejected silently.
   - **External Protection**: For external recipients (e.g. Gmail), outgoing recall notices are suppressed to avoid confusion.

### 📱 Triggering Message Recall

| Client Environment | Action | Detection |
| :--- | :--- | :--- |
| **PC Microsoft Outlook** | Open sent email, select File / Actions ➜ **"Recall This Message"** | `X-MS-Exchange-Organization-Recall-Action` header or `Recall:` / `撤回:` subject prefix |
| **Mobile / Webmail (iOS, Android)** | Open "Sent Items", tap **Reply**, prepend **`#recall`** to Subject and send | Targets original Message-ID via `In-Reply-To` / `References` |

### 🛠️ Container Configuration Guide (`/etc/dovecot/recall.env`)

Configuration is stored directly in `/etc/dovecot/recall.env` inside the container:

```bash
docker exec -it mailserver vi /etc/dovecot/recall.env
```

Default content:
```ini
ENABLE_RECALL="yes"        # Enable recall system (yes / no)
RECALL_DELAY_SECONDS=10    # Layer 1 delay buffer in seconds (0 to disable)
RECALL_MAX_HOURS=2         # Layer 2 same-domain expunge time limit in hours
```

### 💡 Protocol Notes (POP3 vs IMAP)

- **IMAP / Webmail**: Real-time bi-directional sync; expunged messages disappear immediately from the recipient's screen.
- **POP3**:
  - During the initial 10-second delay buffer, the email is not yet in the mailbox, so POP3 clients cannot fetch it (100% intercepted).
  - If already downloaded to a local `.pst` file beyond the buffer window, the server copy is expunged, but the local file cannot be deleted remotely (noted in the status report).

---

## 📬 8. First-Login Welcome Email & AD Language Configuration (`preferredLanguage`)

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

## 💾 9. Mailbox Quota Management & Customization Guide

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

4. **Automatic Trash & Junk Cleanup (`15-autoexpunge.conf`)**:
   - Messages in `Trash` / `Deleted Items` and `Junk` / `Spam` are automatically and permanently purged **30 days after being moved there** (counted from move time, not original sent date; does not affect the `SPAM_EMAIL` quarantine `INBOX`).
   - To adjust retention days (e.g., `60d`, `90d`) or disable (`autoexpunge = 0`), edit `/etc/dovecot/conf.d/15-autoexpunge.conf` and reload without restarting:
     ```bash
     docker exec -it mailserver vi /etc/dovecot/conf.d/15-autoexpunge.conf
     docker exec -it mailserver doveadm reload
     ```



---

## 🌐 Multi-Domain Hosting Architecture (`maildomain` CLI)

This mail server supports hosting multiple domains on a single container while remaining 100% backward-compatible with legacy single-domain deployments:

- **Shared Mail Hostname & Single TLS Certificate (Route 1)**: All hosted domains point their `MX`, `IMAP`, `POP3`, and `SMTP` records to the primary `HOST_NAME` (e.g., `mail.test.com`), sharing one TLS certificate with zero SNI maintenance overhead.
- **Per-Domain OpenDKIM & Rspamd Keys**:
  - Primary domain retains its legacy key path `/etc/opendkim/keys/default.{private,txt}` (automatically adopted by `maildomain list / dkim / check`).
  - Secondary domains store 2048-bit RSA keys under `/etc/opendkim/keys/<domain>/default.{private,txt}`, registered in `KeyTable`, `SigningTable`, `TrustedHosts`, and synced to `/var/lib/rspamd/dkim/<domain>.dkim.key`.
- **Per-Domain Built-in System Mailboxes & Dynamic Spam Quarantine**:
  - `maildomain add <domain>` creates decoupled local accounts `postmaster_<domain>` (`postmaster@<domain>`, receiving `abuse@` and `mailer-daemon@`) and `spam_<domain>` (`spam@<domain>`).
  - Rspamd (`quarantine_redirect.lua`, `reject` tier) and Dovecot Sieve (`autoreply_handler.sieve`, `add header` tier) dynamically route quarantined spam to each recipient domain's own `spam@<domain>` mailbox.
- **Safe Removal**: `maildomain del <domain>` removes secondary domain configs, DKIM keys, and built-in auth entries while preserving `/home/vmail/*@<domain>` mail files on disk; deleting the `PRIMARY` domain is blocked.


---

## 🗂️ Monthly Log Rotation & Automated Archival (`maillog` / `secure` ➔ `postmaster`)

Container-internal `crond` (managed by `supervisord`, completely independent from the host crontab) handles monthly log rotation and automated archival:

- **Monthly Rotation (`/etc/logrotate.d/syslog-monthly`)**: Both `/var/log/maillog` and `/var/log/secure` rotate **monthly**, keep **12 months**, use `dateext` + `dateyesterday`, compress with **`bzip2` (`.bz2`)**, and signal `rsyslogd` (`HUP`).
- **Scheduled Delivery (`/etc/cron.d/kafeiou-monthly-logs`)**: Runs on the **2nd of every month at 06:00** (`0 6 2 * *`), invoking `/usr/lib/dovecot/sieve-pipe/send_monthly_logs.py` to email the previous month's `.bz2` archives to the primary `postmaster@<DOMAIN_NAME>` mailbox.
- **Attachment Size Limit**: Defaults to `LOG_REPORT_MAX_MB=0` (unlimited, governed by Postfix `message_size_limit`); set a positive integer (e.g. `-e LOG_REPORT_MAX_MB=50`) to enforce a custom cap.

### Verification & Troubleshooting Commands
```bash
# 1. Verify crond status, schedule file, and cron logs
docker exec -it mailserver supervisorctl status crond
docker exec -it mailserver cat /etc/cron.d/kafeiou-monthly-logs
docker exec -it mailserver tail -n 20 /var/log/cron

# 2. Dry-run logrotate rules (simulates without rotating files)
docker exec -it mailserver logrotate -d /etc/logrotate.d/syslog-monthly

# 3. Dry-run monthly log mailer (omit --dry-run to send an actual test email to postmaster)
docker exec -it mailserver python3 /usr/lib/dovecot/sieve-pipe/send_monthly_logs.py --dry-run
```
