# 🛡️ Rspamd Mail Security & Web Management Guide

This project deeply integrates the high-performance **Rspamd Spam Filtering Engine**, **ClamAV Antivirus Scanning**, **Multi-dimensional Whitelists/Blacklists**, **Deep Archive Inspection**, and a **Zero-Bounce Quarantine (`SPAM_EMAIL`)** architecture to provide comprehensive enterprise email security.

---

## 🏛️ 1. System Filtering Architecture & Processing Flow

```mermaid
graph TD
    Sender["External Sender / Client"] -->|"SMTP :25/:465/:587"| Postfix["Postfix MTA"]
    Postfix -->|"Milter Stream Analysis"| Rspamd["Rspamd Core Engine (:11334)"]
    
    subgraph Analysis ["Multi-Layer Inspection"]
        Rspamd -->|"Protocol & Origin Checks"| Proto["SPF / DKIM / DMARC / MX Check / Phishing"]
        Rspamd -->|"List & Content Matching"| Maps["Whitelists / Blacklists / Keywords / Attachments"]
        Rspamd -->|"Antivirus Scan (:3310 socket)"| ClamAV["ClamAV Malware & Virus Inspection"]
        Rspamd -->|"Statistical Learning"| Bayes["Valkey/Redis Bayesian Neural Network"]
    end
    
    Analysis --> Score{"Score & Action Evaluation"}
    
    Score -->|Score < 8 points| Clean["[Clean Mail] Pass through ➔ Deliver to User Maildir Inbox"]
    Score -->|Score 8 ~ 14.9 points| TagSubject["[Suspicious Mail] rewrite_subject tag ➔ Inbox"]
    Score -->|add_header default 15 ~ 29.9| UserJunk["[Medium Spam] Sieve Dual-Delivery ➔ User Junk (30d auto-purge) + Copy to SPAM_EMAIL"]
    Score -->|reject default ≧ 30| Quarantine["[High-Score Spam] Zero-Bounce Redirect ➔ SPAM_EMAIL Only (Hidden from User)"]
```

> 💡 All action thresholds can be tuned live anytime in Rspamd Web UI under **Configuration ➔ Actions** (no code edits or container restarts required).

---

## 🌐 2. Web Management Console (Web UI)

Rspamd includes a modern Web UI providing real-time throughput metrics, online rule adjustments, map maintenance, and scan/learn tools.

### 🔑 Login Information & URL
- **Web UI URL**: `http://<SERVER_IP>:11334`
  > 💡 **Note**: If a reverse proxy (e.g., Nginx, Proxmox Mail Gateway, or Apache SSL certificate) is configured in front of the host, it can also be accessed securely via `https://<DOMAIN_NAME>:11334` or a designated subpath.
- **Default Admin Password**: **`kafeiou.pw`**

---

### 🔒 Changing the Web UI Password

To change the default administrator password, follow these steps on the host machine:

#### Step 1: Generate a New Password Hash
```bash
docker exec -it mailserver rspamadm pw --encrypt -p 'YourNewPassword'
```
*Output example: `$2$tmssocwxeoue5888d64preqqkn5sx733$om8jyy4agf9qff5rdcmkk4t6hk4nzhrnyd51eo14fqqtmaq1suey`*

#### Step 2: Update Configuration File
Edit `local.d/worker-controller.inc` in your persistent host `mailserver_rspamd_conf` directory:
```ini
password = "$2$your_generated_hash_string";
bind_socket = "0.0.0.0:11334";
```

#### Step 3: Reload Rspamd Instantly (No Container Restart Required)
```bash
docker exec -it mailserver rspamadm control reload
```

---

## 📦 3. Zero-Bounce Quarantine & `SPAM_EMAIL` Retrieval Mechanism

Traditional mail servers that immediately reject spam with `5xx Reject` introduce two major risks:
1. **Directory Harvesting / Probing**: Spammers can verify the existence of internal user accounts based on rejection statuses.
2. **Loss of Critical False Positives**: Legitimate business emails with slight SPF misconfigurations would be lost permanently with no way to recover them.

### 🛡️ Built-in Zero-Bounce Protection:
1. **Zero-Bounce Policy**: In [`actions.conf`](rspamd/local.d/actions.conf), `reject` is set to `null`. High-scoring spam (≧ 15 points) executes `add_header` (injecting `X-Spam: YES` and `X-Rspamd-Action: add header`).
2. **Automated Quarantine Routing**: Postfix catches these headers via [`milter_header_checks`](postfix_config/milter_header_checks) and silently executes a `REDIRECT` to the configured **`SPAM_EMAIL`** mailbox (e.g. `spam@kafeiou.pw`, defaults to `postmaster`).

---

### 🎣 Retrieving False Positives from the Quarantine Mailbox

If a colleague reports a missing client email, the administrator can easily recover it:

1. **Open Mail Client**: Log in to the dedicated **`SPAM_EMAIL`** account (e.g., `spam@kafeiou.pw`) using Thunderbird, Outlook, or Webmail.
2. **Identify the Quarantined Message**:
   - Headers clearly state:
     - `X-Spam: YES`
     - `X-Rspamd-Action: add header`
     - `X-Quarantine-Reason: High spam score`
3. **One-Click Recovery**: Simply **Forward** or **Resend** the email to the original recipient. Zero business disruption!

---

## 📑 4. Whitelists & Blacklists Management (Web UI)

All project-specific custom definitions (blacklists, whitelists, regexes, dangerous attachments, and quarantine redirection) are consolidated under `/etc/rspamd/kafeiou.d/` and loaded via non-intrusive `.include` directives and native `rspamd.local.lua`:
- **`kafeiou_multimap.conf`**: Defines local whitelists/blacklists, subject filters, and dangerous attachments. Automatically included by `local.d/multimap.conf`.
- **`kafeiou_groups.conf`**: Registers symbol groups, default weights, and descriptions (including map filenames) for all custom rules. Automatically included by `local.d/groups.conf` so admins can search and tune scores directly in the Web UI **Symbols** tab.
- **`kafeiou_spf.conf`**: Defines SPF whitelist exception IPs. Automatically included by `local.d/spf.conf`.
- **`kafeiou_regexp.conf`**: Defines custom regex rules. Automatically included by `local.d/regexp.conf`.
- **`quarantine_redirect.lua`**: Quarantine postfilter, safely loaded on startup by `/etc/rspamd/rspamd.local.lua`.
- **Redundant Files Removed**: Deprecated or upstream-duplicate files (`ratelimit.conf`, `greylist-whitelist-domains.inc`, `mx_check.conf`, `phishing.conf`) in `local.d/` have been removed.

Administrators do not need to edit text files on the server directly. You can manage maps visually via the **Rspamd Web UI**:

1. Log in to `http://<SERVER_IP>:11334`.
2. Go to **"Configuration" ➔ "Maps"** in the top navigation bar.
3. Click on the corresponding map to add, delete, or modify entries. **Changes take effect immediately upon saving**!

---

### 🎚️ Custom Maps & Symbols Live Score Tuning (`Symbols` Tab)

All custom map rules are registered via `kafeiou_groups.conf` under the **`kafeiou_custom`** group (and the 5 AHBL rules from `local.d/multimap.conf` under the **`ahbl_custom`** group).

**How to search and tune scores in the Web UI:**
1. Open the **"Symbols"** tab in the top navigation bar.
2. Search by **`kafeiou_custom`**, **`ahbl_custom`**, any **Symbol name**, or any **map filename** (e.g. `blacklist.inc`, `bad_extensions.map`).
3. Edit the score on the right and click **Save**—changes are persisted automatically to `/var/lib/rspamd/rspamd_dynamic` and **take effect immediately** (no container restart required).

#### `kafeiou_custom` Custom Maps Reference (`/etc/rspamd/kafeiou.d/`)

| Category | Symbol Name | Map File | Default Score | Description |
| :--- | :--- | :--- | :---: | :--- |
| **Whitelist** | `LOCAL_WL_DOMAIN` | `local_wl_domain.inc` | `-10.0` | Whitelisted sender domains |
| **Whitelist** | `LOCAL_WL_FROM` | `local_wl_from.inc` | `-10.0` | Whitelisted sender email addresses |
| **Whitelist** | `LOCAL_WL_IP` | `local_wl_ip.inc` | `-10.0` | Whitelisted source IPs / CIDRs |
| **Blacklist** | `CUSTOM_BLOCK_HEADER` | `blacklist.inc` | `40.0` | Blocked From-header domains (Regex supported) |
| **Blacklist** | `LOCAL_BL_FROM` | `local_bl_from.map.inc` | `15.0` | Blacklisted sender emails (Regex supported) |
| **Blacklist** | `LOCAL_BL_IP` | `local_bl_ip.map.inc` | `15.0` | Blacklisted source IPs / CIDRs (plain IP/CIDR only, no Regex) |
| **Blacklist** | `LOCAL_BL_RCPT` | `local_bl_rcpt.map.inc` | `15.0` | Blacklisted recipient emails (Regex supported) |
| **Subject** | `W_SPAM_SUBJECT` | `w_spam_subject.inc` | `2.0` | Custom spam subject keywords list 1 (Regex supported) |
| **Subject** | `W_SPAM_SUBJECT_2` | `w_spam_subject_2.inc` | `2.0` | Custom spam subject keywords list 2 (Regex supported) |
| **Subject** | `W_SPAM_SUBJECT_DENY` | `w_spam_subject_deny.inc` | `100.0` | Custom subject deny list (Regex supported) |
| **Body** | `W_CONTENT_SPAM_TEXT` | `content_keywords.map` | `10.0` | Custom body spam keywords (Regex supported) |
| **Attachment** | `BAD_ATTACHMENT` | `bad_extensions.map` | `15.0` | Dangerous attachment file extensions |
| **Attachment** | `BAD_ARCHIVE_ATTACHMENT` | `bad_extensions.map` | `15.0` | Dangerous file extensions inside archives |

> 💡 **Note (`ahbl_custom` group)**: The 5 built-in AHBL rules in `local.d/multimap.conf` (`AHBL_SPAMSIGNS_BODY`, `AHBL_SPAMSIGNS_CS`, `AHBL_BADREP_DOMAINS_URL`, `AHBL_SPAMSIGNS_SUBJECT`, `AHBL_SPAMEMAIL_FROM` backed by `/etc/rspamd/local.d/ahbl/`) are also registered and searchable under `ahbl_custom` in the **Symbols** tab.

---

### 📋 Common Maps & Practical Examples:

#### ① Domain Whitelist (`LOCAL_WL_DOMAIN`)
- **Map Path**: `$CONFDIR/kafeiou.d/local_wl_domain.inc`
- **Effect**: Whitelists all incoming emails from specified trusted domains.
- **Example Entries**:
  ```text
  google.com
  microsoft.com
  smile.taipei
  important-partner.com.tw
  ```

#### ② Sender Email Whitelist (`LOCAL_WL_FROM`)
- **Map Path**: `$CONFDIR/kafeiou.d/local_wl_from.inc`
- **Effect**: Whitelists specific VIP or partner email addresses.
- **Example Entries**:
  ```text
  boss@partner-company.com
  vip-service@bank.com.tw
  ```

#### ③ IP / Subnet Whitelist (`LOCAL_WL_IP`)
- **Map Path**: `$CONFDIR/kafeiou.d/local_wl_ip.inc`
- **Effect**: Whitelists internal subnets, static branch IPs, or relay servers.
- **Example Entries**:
  ```text
  10.192.130.0/24
  192.168.1.100
  203.0.113.50
  ```

#### ④ Domain Blacklist (`CUSTOM_BLOCK_HEADER`)
- **Map Path**: `$CONFDIR/kafeiou.d/blacklist.inc`
- **Effect**: Adds **+40.0 points** immediately, triggering quarantine redirection.
- **Example Entries**:
  ```text
  phishing-scam.xyz
  spammer-network.top
  ```

#### ⑤ Sender Blacklist (`LOCAL_BL_FROM`)
- **Map Path**: `$CONFDIR/kafeiou.d/local_bl_from.map.inc`
- **Example Entries**:
  ```text
  service@fake-bank-alert.com
  lottery-winner@promo.net
  ```

#### ⑥ Absolute Subject Deny Rules (`W_SPAM_SUBJECT_DENY`)
- **Map Path**: `$CONFDIR/kafeiou.d/w_spam_subject_deny.inc`
- **Effect**: Regex-based subject matching. Adds **+100.0 points** for absolute quarantine!
- **Example Entries**:
  ```text
  /online casino/i
  /lottery winner.*claim now/i
  /Bitcoin.*Transfer.*Claim/i
  /urgent.*wire transfer.*verification/i
  ```

#### ⑦ Body Content Keyword Filter (`W_CONTENT_SPAM_TEXT`)
- **Map Path**: `$CONFDIR/kafeiou.d/content_keywords.map`
- **Example Entries**:
  ```text
  /daily high income guaranteed/i
  /claim government subsidy/i
  /Your account has been suspended.*click here/i
  ```

#### ⑧ Dangerous File Extension Blocker (`BAD_ATTACHMENT` / `BAD_ARCHIVE_ATTACHMENT`)
- **Map Path**: `$CONFDIR/kafeiou.d/bad_extensions.map`
- **Effect**: Blocks malicious executables directly attached or **packed inside ZIP/RAR archives** (+15.0 points).
- **Default Blocklist**:
  ```text
  exe
  bat
  vbs
  scr
  js
  cmd
  ps1
  hta
  jar
  ```

---

## 🧠 5. ClamAV Antivirus & Bayesian Machine Learning

### 🦠 ClamAV Integration
- Rspamd passes all email attachments to ClamAV via `/var/run/clamd.scan/clamd.sock` for virus, worm, and trojan scanning.
- Infected emails are tagged and quarantined automatically according to policy.

### 📚 Bayesian Classifier Training & Auto-Learning
Rspamd uses statistical learning to recognize vocabulary patterns of clean mail (Ham) and spam (Spam):

> 💡 **Activation Threshold**: By default, Bayes requires at least **200 Ham + 200 Spam** learned messages (`min_learns = 200`) before actively scoring (`BAYES_SPAM` / `BAYES_HAM`). Check progress anytime with `docker exec -it mailserver rspamc stat | grep -iE "learned|bayes"`.

#### Method A: Via Web UI ("Scan / Learn")
1. Go to the **"Scan / Learn"** tab in the Web UI and paste the **full raw email source (including headers)**.
2. Choose an action:
   - **Scan message**: Dry-run score & matched symbols only (**does not learn**; ideal for debugging false positives).
   - **Upload Ham (Learn Ham)**: Train a falsely flagged legitimate email as clean mail.
   - **Upload Spam (Learn Spam)**: Train a missed spam email as spam.

#### Method B: Via CLI Folder Batch Training (Quickly Reach 200 Messages)
```bash
# Batch-learn clean mail (Ham) from a clean user's inbox
docker exec -it mailserver rspamc learn_ham /home/vmail/<user@domain>/Maildir/cur/

# Batch-learn spam from the confirmed quarantine mailbox
docker exec -it mailserver rspamc learn_spam /home/vmail/<SPAM_EMAIL>/Maildir/cur/
```

#### Method C: Enable Automatic Learning (`autolearn = true`)
- **What it does**: When enabled, Rspamd automatically trains itself on **clearly low-scoring clean emails** (as Ham) and **high-scoring spam** (as Spam) without manual intervention, continuously improving accuracy over time.
- **How to enable**: Create or edit `/etc/rspamd/local.d/classifier-bayes.conf`:
  ```hcl
  autolearn = true;
  ```
  Restart the container (`docker restart mailserver`) to apply (learned data persists in Valkey / `mailserver_rspamd_var`).

---

## ♻️ 6. Inbound Email Deduplication (Message-ID Deduplication)

This project includes a built-in **Inbound Duplicate Email Filter** (`/etc/rspamd/kafeiou.d/dedup.lua`) powered by an Rspamd Prefilter (`DEDUP_MESSAGE_ID`) and local Valkey (Port `6379`). It prevents duplicate emails in user inboxes caused by remote mail server retries or backup MX redeliveries.

### ⚙️ How It Works & Guardrails
- **Key Format & TTL**: Stores `dedup:<lowercase_recipient>:<Message-ID>` in Valkey (`SET ... NX EX 86400`), blocking duplicates for **24 hours (86400 seconds)** by default.
- **Silent Discard (Zero-Bounce)**: When a duplicate is detected, Rspamd returns a Milter `discard` action—silently dropping the duplicate without sending a bounce while skipping further scans to save CPU/RAM.
- **Built-in Safety Exclusions**:
  - Skips **authenticated outbound users** (`task:get_user()`) and **local submissions** (no IP, `127.0.0.1`, `::1`) to protect internal system notifications and message recall fallback re-injections, while remaining compatible with LAN Mail Gateways / NAT relays.
  - Skips messages **without a `Message-ID` header** (which Rspamd reports as `'undef'`), preventing false drops of device alert emails.
  - Only runs for **single-recipient** deliveries (`#rcpts == 1`) to avoid cross-recipient interference.
  - **Fail-Open**: If Valkey is unreachable or times out, emails are allowed through automatically so no mail is ever lost.

### 🔍 How to Inspect & Debug
This container runs **Valkey** on standard port **`6379`** (use `valkey-cli`, not `redis-cli -p 7379`):

```bash
# 1. List active deduplication keys (recommended: --scan does not block Valkey under heavy load)
docker exec -it mailserver valkey-cli --scan --pattern "dedup:*"

# (Alternatively, for small test environments)
docker exec -it mailserver valkey-cli keys "dedup:*"

# 2. Check remaining TTL (in seconds) for a specific key
docker exec -it mailserver valkey-cli TTL "dedup:<recipient>:<Message-ID>"

# 3. Manually delete a key during testing to allow re-delivery
docker exec -it mailserver valkey-cli DEL "dedup:<recipient>:<Message-ID>"

# 4. Check Rspamd logs for discarded duplicates
docker exec -it mailserver grep "Duplicate email discarded" /var/log/rspamd/rspamd.log
```

### 🔧 How to Disable or Customize

#### Method A: Toggle the Lua Flag or Adjust TTL (Recommended)
1. Edit `/etc/rspamd/kafeiou.d/dedup.lua` (persisted in the `/etc/rspamd` volume):
   ```lua
   local DEDUP_ENABLED = false  -- Set to false to completely disable deduplication
   local DEDUP_TTL     = 86400  -- Or customize block window in seconds (e.g., 3600 = 1 hour)
   ```
2. Restart the Docker container to apply changes:
   ```bash
   docker restart mailserver
   ```

#### Method B: Disable at the Entry Point
1. Comment out the loader line in `/etc/rspamd/rspamd.local.lua`:
   ```lua
   -- pcall(dofile, "/etc/rspamd/kafeiou.d/dedup.lua")
   ```
2. Run `docker restart mailserver` to restart the container and apply changes.

---

## ⚡ 7. Administrator Command Cheat Sheet

| Task | Command |
| :--- | :--- |
| **Reload Rspamd (No downtime)** | `docker exec -it mailserver rspamadm control reload` |
| **Generate Password Hash** | `docker exec -it mailserver rspamadm pw --encrypt -p '<new_password>'` |
| **Test Config Syntax** | `docker exec -it mailserver rspamadm configtest` |
| **Tail Live Scan Logs** | `docker exec -it mailserver tail -f /var/log/rspamd/rspamd.log` |
| **View Statistics Counters** | `docker exec -it mailserver rspamc stat` |
| **Test Scan a Single EML File** | `docker exec -it mailserver rspamc symbols < /path/to/mail.eml` |
| **Inspect Valkey Dedup Cache** | `docker exec -it mailserver valkey-cli --scan --pattern "dedup:*"` |
| **Refresh Runtime SBOM Cache** | `docker exec -it mailserver python3 /usr/lib/dovecot/sieve-pipe/generate_sbom.py` |
| **Multi-Domain DKIM & Quarantine** | `docker exec -it mailserver maildomain list` / `maildomain add <domain>` (auto-routes spam per domain to `spam@<domain>`) |

---

## 📦 8. Built-in SBOM (Software Bill of Materials) Web UI Plugin

This project includes a **password-protected SBOM viewer** integrated with the Rspamd Web UI so administrators can inspect the container OS, core mail services, custom modules, and all installed RPM package versions for CVE and security update auditing.

### 🔍 How to Use
1. Log in to the Rspamd Web UI (`http://<SERVER_IP>:11334`) and click **`SBOM`** in the top navigation bar (or open `http://<SERVER_IP>:11334/sbom.html` directly).
2. **Shared Controller Authentication**: The page automatically reuses your Rspamd Web UI session password (or prompts for the Rspamd Controller password if opened directly). Data is fetched exclusively through Rspamd's password-protected `/maps` and `/getmap` APIs from `/var/lib/rspamd/sbom-cache.json`—**package inventories are never exposed as unauthenticated static files**.
3. **Search & Export**:
   - Use the live search box (e.g. `openssl`, `postfix`, `dovecot`, `rspamd`) to filter across all sections; matching sections expand automatically.
   - Click **`Export CycloneDX 1.5 (JSON)`** to download a standard CycloneDX 1.5 SBOM with `pkg:rpm/rocky/...` PURLs—ready for **Trivy, Grype, or Dependency-Track** vulnerability scanning.
   - Click **`Export CSV`** for spreadsheet / compliance audits.

### 🛡️ Rspamd Upgrade Safety
The SBOM plugin is decoupled so **future Rspamd upgrades will not break it**:
- **Standalone UI**: `/usr/share/rspamd/www/sbom.html` is self-contained with zero dependency on Rspamd's internal frontend JS.
- **Stable Official API**: `/etc/rspamd/kafeiou.d/sbom_map.lua` uses only Rspamd's long-standing `rspamd_config:add_map` + `/getmap` API and is loaded via `pcall`, so it never risks crashing Rspamd.
- **Self-Healing Navbar Link**: If an Rspamd RPM upgrade overwrites `/usr/share/rspamd/www/index.html`, `setup.sh` idempotently re-injects the `SBOM` navbar link on container startup (and `/sbom.html` always remains directly accessible).
