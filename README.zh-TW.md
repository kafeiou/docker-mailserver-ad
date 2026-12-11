# Docker-MailServer-AD

🌐 **Language / 語言 / Ngôn ngữ**:  
[English](README.md) | [繁體中文](README.zh-TW.md) | [简体中文](README.zh-CN.md) | [Tiếng Việt](README.vi.md)

---

## 📌 專案簡介
這是一個功能完整且經過整合的 Postfix 郵件伺服器 Docker 容器，具備 Microsoft Active Directory (LDAP) 帳號後端驗證、Rspamd 垃圾郵件過濾、ClamAV 病毒掃描、OpenDKIM 數位簽章以及信箱配額 (Quota) 管理支援。

- **GitHub 專案庫**: [https://github.com/kafeiou/docker-mailserver-ad](https://github.com/kafeiou/docker-mailserver-ad)
- **線上設定產生器**: [https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html](https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html)
- **系統架構與維運指南**: [ARCHITECTURE.zh-TW.md](ARCHITECTURE.zh-TW.md) | [線上互動架構圖](https://kafeiou.github.io/docker-mailserver-ad/architecture.html)
- **Rspamd 安全防護與 Web 控制台指南**: [RSPAMD.zh-TW.md](RSPAMD.zh-TW.md) | [線上互動指南](https://kafeiou.github.io/docker-mailserver-ad/rspamd.html)
- **無 AD 獨立部署版（內建 LLDAP Web 帳號管理）**: [standalone-ldap/README.zh-TW.md](standalone-ldap/README.zh-TW.md)

---

## 🚀 主要特色
- **帳號與信箱可獨立分離**：登入帳號名稱必須為純帳號/工號（`sAMAccountName` / `uid`，例如：帳號 `520001`，信箱 `william@smile.taipei`），嚴格禁止使用含 `@網域` 或 Email 地址登入。
- **Active Directory / OpenLDAP 認證**：預設採用標準 Port 389，支援設定 `ENABLE_LDAPS=true` 切換為 Port 636 (LDAPS TLS 加密)，相容 Windows Server 2008R2~2025、NethServer 8+、群暉 AD 與 OpenLDAP。若沒有 Microsoft Active Directory 伺服器，建議可安裝 **[NethServer 8（或以上版本）](https://www.nethserver.org/)** 替代（或使用 [standalone-ldap/](standalone-ldap/README.zh-TW.md)）。
- **Postfix 郵件傳輸代理 (MTA)**。
- **Dovecot IMAP / POP3 / LMTP 伺服器**。
- **Email 驅動智慧自動回覆 (Auto-Reply / Vacation)**：支援透過傳統郵件指令或區網獨立 GPU Ollama 本機端 AI 口語設定休假/銷假（支援繁中、簡中、越文、英文），無 Webmail 亦可輕鬆使用。
- **OpenDKIM**：郵件數位簽章與驗證。
- **Rspamd**：高效能垃圾郵件過濾引擎與 Web 控制台。
- **ClamAV**：內建防毒掃描。
- **信箱配額限制 (Quota)**：預設 50GB（系統一律啟用，超過 95% 時自動發送預警通知，可彈性調整）。
- **新帳號首次登入歡迎信 (First-Login Localized Welcome Email)**：新進同仁首次以收信軟體（Outlook、Thunderbird、iOS、Android）連線時，系統自動依據 Active Directory 的 `preferredLanguage` 屬性（支援繁中、簡中、英文、越文、法文、德文、日文、西文，保底英文）將包含伺服器參數、動態容量配額與設定教學的專屬歡迎信投遞至收件匣。

---

## 🔌 支援通訊協定與通訊埠 (Ports)

| 通訊協定 | Port | 加密方式 |
| :--- | :--- | :--- |
| **SMTP** | `25` | 明碼 / STARTTLS |
| **SMTPS** | `465` | SSL/TLS |
| **Submission** | `587` | STARTTLS |
| **POP3** | `110` | 明碼 / STARTTLS |
| **POP3S** | `995` | SSL/TLS |
| **IMAP** | `143` | 明碼 / STARTTLS |
| **IMAPS** | `993` | SSL/TLS |
| **ManageSieve** | `4190` | TLS |
| **Rspamd Web UI** | `11334` | HTTP (建議搭配 Reverse Proxy) |

---

## ⚙️ 快速開始

### 方式一：使用線上產生器（強烈推薦）
前往 [線上設定產生器 (Online Generator)](https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html)，可於瀏覽器圖形化填寫並一鍵產出 `docker-compose.yaml` 或 `docker run` 指令。

---

### 方式二：使用 Docker Compose (`docker-compose.yaml`)

1. 建立 `docker-compose.yaml` 檔案：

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
      # - OLLAMA_HOST=http://192.168.1.100:11434  # 區網獨立 GPU Ollama 伺服器 (支援 4 語系口語請假)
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

2. 啟動服務：
```bash
docker compose up -d
```

---

## 👤 內建本機帳號（`postmaster` / `spam`）與 `localuser` 管理指令

容器首次啟動會**自動建立兩個內建本機系統信箱**（完全獨立於 AD/LDAP，就算 AD 有同名帳號也一律優先使用內建本機帳號，**無需再到 AD/LDAP 手動建立 `spam` 帳號**）：
- **`postmaster@test.com`**：系統管理信箱（`abuse@`、`mailer-daemon@` 自動導向此信箱，且每月 2 號自動將上月 `maillog` 與 `secure` 壓縮為 `.bz2` 寄送至此）。
- **`spam@test.com`**：Rspamd 垃圾信隔離專屬信箱。

### 取得初始隨機密碼
首次啟動時會各自產生 16 碼高強度隨機密碼，**僅印出於 Docker 日誌一次**（硬碟不留明文密碼檔）：
```bash
docker logs mailserver | grep -A 8 "INITIAL BUILT-IN LOCAL ACCOUNTS"
```

### 本機帳號管理指令 (`localuser`)
本機登入帳號與 Email 地址**完全脫鉤**（與 AD `sAMAccountName` / `mail` 一致，例如以短帳號 `postmaster` 登入 `postmaster@test.com`、以 `spam` 登入 `spam@test.com`）：
```bash
# 修改密碼（以登入短帳號指定；若日後忘記或 docker logs 已清空，直接重設即可）
docker exec -it mailserver localuser passwd postmaster
docker exec -it mailserver localuser passwd spam

# 額外新增自訂本機帳號（登入帳號與 Email 可不同，即使 AD 維護中也能收發信）
docker exec -it mailserver localuser add sysadmin billing@test.com

# 列出或刪除自訂本機帳號（內建 postmaster / spam 受保護禁止刪除）
docker exec -it mailserver localuser list
docker exec -it mailserver localuser del sysadmin
```
> 💡 **純本機模式（無 LDAP）**：若環境變數將 `HOST_IP` 留空，容器會自動停用 Postfix / Dovecot 的 LDAP 查詢，完全改以 `localuser` 管理的本機帳號獨立運作。

---

## 🌐 多網域管理 (`maildomain` 指令)

若需要在同一台伺服器承載多個郵件網域，所有網域皆共用主網域的 `HOST_NAME` 與單一 TLS 憑證（零 SNI 維護負擔），並透過內建 **`maildomain`** 指令一鍵完成各網域獨立的 **2048-bit OpenDKIM / Rspamd 簽章金鑰**、**`postmaster_<網域>`**（`postmaster@` + `abuse@`）與 **`spam_<網域>`**（依網域分流隔離信箱）：

```bash
# 列出所有托管網域（自動接管既有單網域設定為 PRIMARY）
docker exec -it mailserver maildomain list

# 新增附屬網域（自動完成 Postfix/OpenDKIM/Rspamd 設定、建置 postmaster/spam 並印出 DNS 紀錄）
docker exec -it mailserver maildomain add test2.com

# 查詢主網域（不帶參數）或任一附屬網域的完整 DNS 紀錄（MX、SPF、DKIM TXT、DMARC）
docker exec -it mailserver maildomain dkim
docker exec -it mailserver maildomain dkim test2.com

# 稽核本機設定一致性與即時 DNS 解析狀態
docker exec -it mailserver maildomain check

# 移除附屬網域（保留 /home/vmail 信件檔；主網域受保護禁止刪除）
docker exec -it mailserver maildomain del test2.com
```

---

## 🛠️ 本地建置映像檔
```bash
git clone https://github.com/kafeiou/docker-mailserver-ad.git
cd docker-mailserver-ad
docker build -t kafeiou/docker-mailserver-ad:latest --no-cache .
```
