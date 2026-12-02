# Docker-MailServer-AD

🌐 **Language / 語言 / Ngôn ngữ**:  
[English](README.md) | [繁體中文](README.zh-TW.md) | [简体中文](README.zh-CN.md) | [Tiếng Việt](README.vi.md)

---

## 📌 專案簡介
這是一個功能完整且經過整合的 Postfix 郵件伺服器 Docker 容器，具備 Microsoft Active Directory (LDAP) 帳號後端驗證、Rspamd 垃圾郵件過濾、ClamAV 病毒掃描、OpenDKIM 數位簽章以及信箱配額 (Quota) 管理支援。

- **GitHub 專案庫**: [https://github.com/kafeiou/docker-mailserver-ad](https://github.com/kafeiou/docker-mailserver-ad)
- **線上設定產生器**: [https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html](https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html)
- **系統架構與維運指南**: [ARCHITECTURE.zh-TW.md](ARCHITECTURE.zh-TW.md) | [線上互動架構圖](https://kafeiou.github.io/docker-mailserver-ad/architecture.html)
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
      - SPAM_EMAIL=spam@test.com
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

#### 🤖 如何設定與更換 Ollama AI 模型 (Ollama Model Selection)
若欲啟用口語請假或更換 AI 模型（例如切換為 `qwen2.5:7b`、`qwen2.5:3b`、`qwen3.6:27b-q8_0`），直接於 `docker-compose.yaml` 的 `environment` 調整以下參數即可生效（無需重新 Build 映像檔）：

| 環境變數 | 預設值 | 說明與建議 |
| :--- | :--- | :--- |
| `OLLAMA_HOST` | *(未設定)* | Ollama 伺服器端點，例如 `http://10.192.130.184:11434`。未設定則停用 AI 功能。 |
| `OLLAMA_MODEL` | *(未設定 / 自動探測)* | **欲使用的模型名稱**（例如 `qwen3.8-200k:latest`、`qwen2.5:7b`）。無硬編碼預設值；若留空系統會自動探測 Ollama 伺服器中正在運行或已安裝之模型。 |
| `OLLAMA_TIMEOUT` | `180` | AI 推論超時時間（秒，預設 180 秒）。若使用 GPU 推論通常 3~5 秒即可完成，若為純 CPU 或 27B 大模型建議保留預設 180 秒。 |

**更換模型範例**：
```yaml
    environment:
      - OLLAMA_HOST=http://10.192.130.184:11434
      - OLLAMA_MODEL=qwen3.8-200k:latest   # <-- 直接在此填入欲使用的模型名稱
      - OLLAMA_TIMEOUT=180                # 預設 180 秒超時保護
```
修改存檔後，執行 `docker compose up -d` 即可立即套用新模型！

---

#### 📬 新帳號首次登入歡迎信與 AD 語系設定 (Active Directory preferredLanguage)
系統在使用者首次成功通過 IMAP/POP3 登入時，會讀取 AD 帳號的 `preferredLanguage` 屬性，自動將符合其母語的歡迎信（含連線參數與 Outlook、Thunderbird、iOS、Android 四大客戶端圖文教學）投遞至收件匣。

**Active Directory `preferredLanguage` 屬性設定對照表**：

| 目標語系 | 建議標準填法 | 系統容錯支援值 (大小寫不拘) | 投遞範本檔案 |
| :--- | :--- | :--- | :--- |
| **繁體中文** | `zh-TW` | `tw`, `zh-Hant`, `Hant`, `zh-HK` | `welcome.zh-TW.eml` |
| **簡體中文** | `zh-CN` | `cn`, `zh-Hans`, `Hans`, `zh-SG` | `welcome.zh-CN.eml` |
| **英文** | `en` | `en-US`, `en-GB`, `eng` | `welcome.en.eml` |
| **越南文** | `vi` | `vi-VN`, `vn` | `welcome.vi.eml` |
| **法文** | `fr` | `fr-FR`, `fra` | `welcome.fr.eml` |
| **德文** | `de` | `de-DE`, `deu`, `ger` | `welcome.de.eml` |
| **日文** | `ja` | `ja-JP`, `jp`, `jpn` | `welcome.ja.eml` |
| **西班牙文** | `es` | `es-ES`, `spa` | `welcome.es.eml` |
| **未設定 / 留空 / 其他語言** | *(空白)* 或如 `ko` | 任何不在上述清單中的代碼 | **自動保底英文 (`welcome.en.eml`)** |

> **💡 AD 管理員設定步驟**：
> 1. 開啟 Windows Server「Active Directory 使用者和電腦」(dsa.msc)。
> 2. 上方功能表點選「檢視 (View)」➔ 勾選 **「進階功能 (Advanced Features)」**。
> 3. 雙擊該名使用者 ➔ 切換至 **「屬性編輯器 (Attribute Editor)」** 分頁。
> 4. 找到 `preferredLanguage` 屬性，點擊編輯填入代碼（例如 `zh-TW`、`en` 或 `ja`）並儲存即可。

---

#### 💾 信箱配額管理與修改指南 (Mailbox Quota Management)
本系統**預設一律啟用 50GB 空間配額**，無需設定任何環境變數開關。郵件於 Postfix SMTP 階段即時查詢 Dovecot Quota Policy（Port 12340），滿額時自動拒收以保護磁碟安全。

1. **如何修改全域配額大小**：
   直接掛載或編輯 `/etc/dovecot/conf.d/90-quota.conf`（對應宿主機的 `mailserver_dovecot` Volume）：
   ```ini
   plugin {
     quota_rule = *:storage=100G  # 將 50G 改為您期望的容量（例如 100G、20G）
   }
   ```
   修改儲存後，於宿主機執行以下指令立即生效（無須重啟容器）：
   ```bash
   docker exec -it mailserver doveadm reload
   ```

2. **如何查詢使用者當前用量與配額**：
   ```bash
   docker exec -it mailserver doveadm quota get -u william@smile.taipei
   ```
   終端機將即時列出目前使用容量（KB）、配額上限與已使用百分比。

3. **95% 容量即時警報機制**：
   當同仁信箱使用量衝破 **95%** 時，Dovecot 儲存引擎會於進信當下**即時透過事件觸發**警報信存入收件匣，提醒同仁清理垃圾郵件或過期大檔；系統內建 **90 天（3 個月）冷卻保護**，避免在容量邊界反覆打擾使用者。

---

#### ↩️ 企業級雙層郵件收回指南 (Two-Tier Message Recall)
本系統**預設啟用郵件收回功能**（純系統原生機制，**無需配置 LLM / Ollama 即可完整使用**），支援雙層攔截並於收回後自動回傳狀態報表：

1. **使用者如何發起收回**：
   - **Outlook 桌面版**：直接在「寄件備份」開啟已寄郵件，點擊原生 **「收回這封郵件 (Recall This Message)」** 即可（支援 `Recall:`、`收回:`、`撤回:`、`回收:`）。
   - **手機 / Webmail / Thunderbird 等任意用戶端**：在「寄件備份」開啟原信件並點選「全部回覆 / 回覆」，於**主旨最前方加上 `#recall`** 後寄出即可觸發。

2. **雙層保護與預設時效**：
   - **第一層（出站緩衝攔截，預設 `10` 秒）**：經 Port 465/587 寄出的信件會先於 Postfix Hold 佇列暫留 10 秒；於此期間內收回，**連寄往外部（如 Gmail、客戶端）的郵件都能直接抹除，對方完全收不到**。
   - **第二層（內部信箱強制抹除，預設 `2` 小時）**：信件已進入同網域同事信箱後，在 2 小時內（**無論已讀或未讀**）皆可強制從對方信箱抹除；若含外部收件人，收回請求會被自動攔截不出站，避免外部收到尷尬的收回通知。

3. **如何調整時間或關閉（免重啟容器，熱生效）**：
   直接編輯 `/etc/dovecot/recall.env`（位於持久化 `mailserver_dovecot` Volume 中）：
   ```bash
   docker exec -it mailserver vi /etc/dovecot/recall.env
   ```
   ```env
   ENABLE_RECALL="yes"       # 改為 "no" 可完全關閉收回與出站延遲
   RECALL_DELAY_SECONDS=10   # 第一層出站緩衝秒數（設為 0 則 0 延遲立即寄出）
   RECALL_MAX_HOURS=2        # 第二層內部信箱可收回的時數上限
   ```
   背景精靈（`delayed_queue_daemon.py`）會自動動態偵測設定變更並即時套用。

---

### 方式三：使用 Docker CLI 指令

1. 建立持久化 Volumes：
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

2. 啟動容器：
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
  -e OLLAMA_TIMEOUT=180 \
  -d --restart always --net=host \
  kafeiou/docker-mailserver-ad:latest
```

---

## 🛡️ Rspamd 郵件安全防護與 Web 控制台指南
如需了解 Rspamd 垃圾郵件過濾、Web 控制台操作（`http://<IP>:11334`，預設密碼 `kafeiou.pw`）、零退信隔離（`SPAM_EMAIL` 救援）、黑白名單名冊、危險附件過濾與進站重複郵件去重（`dedup.lua`），請參閱專屬的 **[Rspamd 防護指南 (RSPAMD.zh-TW.md)](RSPAMD.zh-TW.md)**。

---

## 🏛️ 深度系統架構與技術維運指南
如需深入了解 Active Directory 整合細節、郵件安全過濾流程圖與 DKIM/Let's Encrypt 設定手冊，請參閱專屬的 **[系統架構指南 (ARCHITECTURE.zh-TW.md)](ARCHITECTURE.zh-TW.md)**：
- **Active Directory LDAP 設定規範**：帳號小寫規範、`mail` 屬性、`ALIASES` 群組別名、`local_only` 限制。
- **郵件過濾與安全管道**：Postfix + Rspamd + ClamAV + OpenDKIM 處理流程。
- **SSL/TLS 憑證架構**：測試自簽憑證自動補位機制 (`make_fake_cert.sh`) 與宿主機 Certbot DNS-01 申請教學。
- **DKIM & SPF 設定指南**：OpenDKIM 啟用、`getOpenDKIM.sh` 批次多網域金鑰產生、DNS TXT 記錄範本。
- **除錯、效能調校與 Fail2ban 實務**。

---

## 🛠️ 本地建置映像檔
```bash
git clone https://github.com/kafeiou/docker-mailserver-ad.git
cd docker-mailserver-ad
docker build -t kafeiou/docker-mailserver-ad:latest --no-cache .
```
