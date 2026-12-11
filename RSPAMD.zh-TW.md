# 🛡️ Rspamd 郵件安全防護與 Web 控制台維運指南

本專案深度整合了高效能的 **Rspamd 郵件過濾引擎**、**ClamAV 防毒掃描**、**多維度黑白名單**、**危險附件深度解包** 與 **零退信安全隔離（`SPAM_EMAIL`）** 機制，為企業郵件伺服器提供全方位的安全防護。

---

## 🏛️ 1. 系統過濾架構與運作流程

```mermaid
graph TD
    Sender["外部寄件者 / 客戶端"] -->|"SMTP :25/:465/:587"| Postfix["Postfix MTA"]
    Postfix -->|"Milter 串流分析"| Rspamd["Rspamd 核心引擎 (:11334)"]
    
    subgraph Analysis ["多維度安全檢驗"]
        Rspamd -->|"協議與來源檢驗"| Proto["SPF / DKIM / DMARC / MX Check / Phishing"]
        Rspamd -->|"名冊與規則過濾"| Maps["白名單 / 黑名單 / 關鍵字 / 危險附件"]
        Rspamd -->|"防毒掃描 (:3310 socket)"| ClamAV["ClamAV 惡意程式掃描"]
        Rspamd -->|"統計與學習"| Bayes["Valkey/Redis 貝氏神經網路"]
    end
    
    Analysis --> Score{"評分與動作判定"}
    
    Score -->|評分 < 8 分| Clean["【正常信件】允許通過 ➔ 派送至使用者 Maildir 收件匣"]
    Score -->|評分 8 ~ 14.9 分| TagSubject["【可疑信件】rewrite_subject 加上標記 ➔ 收件匣"]
    Score -->|add_header 預設 15 ~ 29.9 分| UserJunk["【中度垃圾信】Sieve 雙份分流 ➔ 使用者 Junk (30天自清) + 抄送 SPAM_EMAIL"]
    Score -->|reject 預設 ≧ 30 分| Quarantine["【高分垃圾信】quarantine_redirect.lua 轉零退信 ➔ 僅導向 SPAM_EMAIL (不進使用者信箱)"]
```

> 💡 上述分數門檻皆可在 Rspamd Web UI 的 **「Configuration」➔「Actions」** 隨時動態調整並即時生效（免改程式碼、免重啟容器）。

---

## 🌐 2. Web 控制台與管理員登入

Rspamd 內建現代化 Web 控制台，提供即時流量統計、過濾規則線上調整、黑白名單管理與掃描學習等功能。

### 🔑 登入資訊與網址
- **Web UI 網址**：`http://<伺服器IP>:11334`
  > 💡 **備註**：若宿主機前端有配置反向代理（如 Nginx、Proxmox Mail Gateway 或 Apache SSL 憑證），亦可透過 `https://<網域名稱>:11334` 或指定子路徑存取。
- **預設管理員密碼**：**`kafeiou.pw`**

---

### 🔒 修改 Web 控制台密碼教學

如需修改預設管理員密碼，請在宿主機執行以下步驟：

#### 步驟 1：產生新密碼加密雜湊（Hash）
```bash
docker exec -it mailserver rspamadm pw --encrypt -p '您的新密碼'
```
*執行後會輸出一段加密字串，例如：`$2$tmssocwxeoue5888d64preqqkn5sx733$om8jyy4agf9qff5rdcmkk4t6hk4nzhrnyd51eo14fqqtmaq1suey`*

#### 步驟 2：更新設定檔
編輯宿主機持久化掛載的 `mailserver_rspamd_conf` 目錄中的 `local.d/worker-controller.inc`：
```ini
password = "$2$您的加密雜湊字串";
bind_socket = "0.0.0.0:11334";
```

#### 步驟 3：即時重載生效（免重啟容器）
```bash
docker exec -it mailserver rspamadm control reload
```

---

## 📦 3. 零退信與 `SPAM_EMAIL` 安全隔離救援機制

傳統郵件伺服器判定垃圾信時若直接回傳 `5xx Reject`（拒收退信），容易引發兩大弊端：
1. **攻擊者探測**：垃圾發信者可藉由退信狀態確認企業帳號是否存在。
2. **重要商務信件遺失**：若客戶的重要詢價信件因 SPF 設定不良而被誤判，將直接遭到拒收而無從找回。

### 🛡️ 專案防護機制：
1. **不拒收（Zero-Bounce）**：在 [`actions.conf`](rspamd/local.d/actions.conf) 中將 `reject` 設為 `null`，評分達 15 分以上時一律執行 `add_header`（注入 `X-Spam: YES` 與 `X-Rspamd-Action: add header`）。
2. **自動轉送隔離**：Postfix 透過 [`milter_header_checks`](postfix_config/milter_header_checks) 攔截垃圾信標頭，自動重定向（`REDIRECT`）至環境變數指定的 **`SPAM_EMAIL`**（如 `spam@kafeiou.pw`，預設為 `postmaster`）。

---

### 🎣 網管如何從隔離信箱找回誤判信件？

若使用者回報未收到客戶信件，管理員可透過以下簡單直覺的方式救援：

1. **開啟郵件軟體**：使用 Thunderbird、Outlook 或 Webmail 登入 **`SPAM_EMAIL`** 專屬信箱（例如 `spam@kafeiou.pw`）。
2. **搜尋與辨識**：
   - 隔離信件標頭會清楚註明：
     - `X-Spam: YES`
     - `X-Rspamd-Action: add header`
     - `X-Quarantine-Reason: High spam score`
3. **一鍵救回**：在郵件客戶端中直接將該信件 **「轉寄 (Forward)」** 或 **「重新發送 (Resend)」** 給原收件同仁，業務零中斷！

---

## 📑 4. 黑白名單與過濾名冊維護 (Web UI 線上管理)

本專案將所有客製化自訂定義（黑白名單、正則規則、危險副檔名與隔離重定向）收斂至專屬的 `/etc/rspamd/kafeiou.d/` 目錄，並透過低侵入性的 `.include` 與原生 `rspamd.local.lua` 進行解耦載入：
- **`kafeiou_multimap.conf`**：定義本地黑白名單、主旨過濾與危險附件，由 `local.d/multimap.conf` 自動引入。
- **`kafeiou_groups.conf`**：註冊所有自訂規則的 Symbol 群組、預設分數與說明（含對應名冊檔名），由 `local.d/groups.conf` 自動引入，讓管理員能直接在 Web UI **Symbols** 分頁搜尋並線上調整分數。
- **`kafeiou_spf.conf`**：定義 SPF 例外 IP 白名單，由 `local.d/spf.conf` 自動引入。
- **`kafeiou_regexp.conf`**：定義客製正則過濾規則，由 `local.d/regexp.conf` 自動引入。
- **`quarantine_redirect.lua`**：隔離重定向過濾器，由 `/etc/rspamd/rspamd.local.lua` 於啟動時安全載入。
- **清理冗餘檔案**：原 `local.d/` 中的 `ratelimit.conf`（已於 `redis.conf` 停用）、`greylist-whitelist-domains.inc`（空檔案）、`mx_check.conf` 及 `phishing.conf`（依循上游預設）已全數清理。

管理員無需手動登入伺服器修改文字檔，亦可直接透過 **Rspamd Web 控制台** 進行視覺化線上管理：

1. 登入 `http://<伺服器IP>:11334`。
2. 點選頂部導覽列的 **「Configuration」➔「Maps」** 分頁。
3. 點選對應的名冊即可線上新增、刪除或修改，**存檔後系統即時自動生效**！

---

### 🎚️ 自訂名冊與 Symbols 線上調分 (`Symbols` 分頁)

所有自訂名冊規則均已透過 `kafeiou_groups.conf` 註冊於群組 **`kafeiou_custom`**（以及 `local.d/multimap.conf` 的 5 條 AHBL 規則於群組 **`ahbl_custom`**）。

**如何於 Web UI 搜尋並調整分數：**
1. 點選頂部導覽列的 **「Symbols」** 分頁。
2. 在搜尋框輸入 **`kafeiou_custom`**、**`ahbl_custom`**、任一 **Symbol 名稱**，或直接輸入 **名冊檔名**（例如 `blacklist.inc`、`bad_extensions.map`）。
3. 直接修改右側分數並按 **Save**，變更會自動持久化至 `/var/lib/rspamd/rspamd_dynamic` 並**即時生效**（無需重啟容器）。

#### `kafeiou_custom` 自訂名冊對照表（`/etc/rspamd/kafeiou.d/`）

| 分類 | Symbol 名稱 | 對應名冊檔案 | 預設分數 | 說明 |
| :--- | :--- | :--- | :---: | :--- |
| **白名單** | `LOCAL_WL_DOMAIN` | `local_wl_domain.inc` | `-10.0` | 信任寄件網域白名單 |
| **白名單** | `LOCAL_WL_FROM` | `local_wl_from.inc` | `-10.0` | 信任寄件者 Email 白名單 |
| **白名單** | `LOCAL_WL_IP` | `local_wl_ip.inc` | `-10.0` | 信任來源 IP / CIDR 白名單 |
| **黑名單** | `CUSTOM_BLOCK_HEADER` | `blacklist.inc` | `40.0` | 封鎖寄件標頭網域黑名單（支援 Regex） |
| **黑名單** | `LOCAL_BL_FROM` | `local_bl_from.map.inc` | `15.0` | 寄件者 Email 黑名單（支援 Regex） |
| **黑名單** | `LOCAL_BL_IP` | `local_bl_ip.map.inc` | `15.0` | 來源 IP / CIDR 黑名單（純 IP/CIDR，不支援 Regex） |
| **黑名單** | `LOCAL_BL_RCPT` | `local_bl_rcpt.map.inc` | `15.0` | 收件者 Email 黑名單（支援 Regex） |
| **主旨過濾** | `W_SPAM_SUBJECT` | `w_spam_subject.inc` | `2.0` | 主旨關鍵字過濾清單 1（支援 Regex） |
| **主旨過濾** | `W_SPAM_SUBJECT_2` | `w_spam_subject_2.inc` | `2.0` | 主旨關鍵字過濾清單 2（支援 Regex） |
| **主旨過濾** | `W_SPAM_SUBJECT_DENY` | `w_spam_subject_deny.inc` | `100.0` | 主旨強制封鎖清單（支援 Regex） |
| **內文過濾** | `W_CONTENT_SPAM_TEXT` | `content_keywords.map` | `10.0` | 內文垃圾關鍵字過濾（支援 Regex） |
| **危險附件** | `BAD_ATTACHMENT` | `bad_extensions.map` | `15.0` | 危險副檔名附件偵測 |
| **危險附件** | `BAD_ARCHIVE_ATTACHMENT` | `bad_extensions.map` | `15.0` | 壓縮檔內含危險副檔名偵測 |

> 💡 **補充（`ahbl_custom` 群組）**：`local.d/multimap.conf` 內建的 5 條 AHBL 規則（`AHBL_SPAMSIGNS_BODY`、`AHBL_SPAMSIGNS_CS`、`AHBL_BADREP_DOMAINS_URL`、`AHBL_SPAMSIGNS_SUBJECT`、`AHBL_SPAMEMAIL_FROM`，對應 `/etc/rspamd/local.d/ahbl/`）亦已一併註冊，可直接在 **Symbols** 分頁搜尋 `ahbl_custom` 調整分數。

---

### 📋 常見名冊與規則實戰範例：

#### ① 網域白名單 (`LOCAL_WL_DOMAIN`)
- **名冊路徑**：`$CONFDIR/kafeiou.d/local_wl_domain.inc`
- **效果**：來自此網域的所有信件免受垃圾評分干擾。
- **範例內容**：
  ```text
  google.com
  microsoft.com
  smile.taipei
  important-partner.com.tw
  ```

#### ② 寄件者 Email 白名單 (`LOCAL_WL_FROM`)
- **名冊路徑**：`$CONFDIR/kafeiou.d/local_wl_from.inc`
- **效果**：精準放行指定外部 VIP 或合作夥伴信箱。
- **範例內容**：
  ```text
  boss@partner-company.com
  vip-service@bank.com.tw
  ```

#### ③ 來源 IP / 網段白名單 (`LOCAL_WL_IP`)
- **名冊路徑**：`$CONFDIR/kafeiou.d/local_wl_ip.inc`
- **效果**：放行公司內部網段、分公司固定 IP 或特定中繼主機。
- **範例內容**：
  ```text
  10.192.130.0/24
  192.168.1.100
  203.0.113.50
  ```

#### ④ 網域黑名單 (`CUSTOM_BLOCK_HEADER`)
- **名冊路徑**：`$CONFDIR/kafeiou.d/blacklist.inc`
- **效果**：命中直接給予 **+40.0 分** 高分，立即觸發轉送至隔離信箱。
- **範例內容**：
  ```text
  phishing-scam.xyz
  spammer-network.top
  ```

#### ⑤ 惡意寄件者黑名單 (`LOCAL_BL_FROM`)
- **名冊路徑**：`$CONFDIR/kafeiou.d/local_bl_from.map.inc`
- **範例內容**：
  ```text
  service@fake-bank-alert.com
  lottery-winner@promo.net
  ```

#### ⑥ 主旨絕對阻擋規則 (`W_SPAM_SUBJECT_DENY`)
- **名冊路徑**：`$CONFDIR/kafeiou.d/w_spam_subject_deny.inc`
- **效果**：支援正則表達式（Regex），命中直接給予 **+100.0 分** 絕對隔離！
- **範例內容**：
  ```text
  /線上百家樂/i
  /發票中獎通知.*請點擊/i
  /Bitcoin.*Transfer.*Claim/i
  /急件.*匯款.*確認/i
  ```

#### ⑦ 內文關鍵字特徵 (`W_CONTENT_SPAM_TEXT`)
- **名冊路徑**：`$CONFDIR/kafeiou.d/content_keywords.map`
- **範例內容**：
  ```text
  /兼職日領/i
  /點此領取政府補助/i
  /Your account has been suspended.*click here/i
  ```

#### ⑧ 危險附件副檔名攔截 (`BAD_ATTACHMENT` / `BAD_ARCHIVE_ATTACHMENT`)
- **名冊路徑**：`$CONFDIR/kafeiou.d/bad_extensions.map`
- **效果**：阻擋直接夾帶或**藏在 ZIP/RAR 壓縮檔內部**的惡意執行檔（命中 +15.0 分）。
- **預設阻擋清單**：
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

## 🧠 5. ClamAV 防毒掃描與貝氏學習（Bayes Learning）

### 🦠 ClamAV 防毒整合
- Rspamd 透過本機 Socket `/var/run/clamd.scan/clamd.sock` 自動將所有郵件附件送交 ClamAV 進行木馬與惡意程式掃描。
- 若附件驗出病毒，將自動標記並依政策進行重寫或隔離處理。

### 📚 貝氏分類器（Bayesian Classifier）訓練與自動學習
Rspamd 內建統計學習能力，記憶正常信（Ham）與垃圾信（Spam）的詞彙特徵：

> 💡 **啟動門檻提醒**：預設需至少學滿 **200 封 Ham + 200 封 Spam**（`min_learns = 200`）才會正式開始打分（`BAYES_SPAM` / `BAYES_HAM`）。可用 `docker exec -it mailserver rspamc stat | grep -iE "learned|bayes"` 查看目前已學習筆數。

#### 方法 A：透過 Web 控制台「Scan / Learn」介面
1. 進入 Web 控制台的 **「Scan / Learn」** 分頁，貼入信件**完整原始碼（含標頭 Header）**。
2. 依需求點選按鈕：
   - **Scan message**：純試算分數與命中規則（**不會學習**，適合查誤判原因）。
   - **Upload Ham (Learn Ham)**：正常信被誤判時，教它這是正常信。
   - **Upload Spam (Learn Spam)**：遇到漏網之魚時，教它這是垃圾信。

#### 方法 B：透過命令列整個資料夾批次訓練（快速突破 200 封）
```bash
# 批次訓練正常郵件 (Ham)：直接指向乾淨的員工收件匣目錄
docker exec -it mailserver rspamc learn_ham /home/vmail/<user@domain>/Maildir/cur/

# 批次訓練垃圾郵件 (Spam)：直接指向確認無誤判的隔離信箱目錄
docker exec -it mailserver rspamc learn_spam /home/vmail/<SPAM_EMAIL>/Maildir/cur/
```

#### 方法 C：啟用全自動學習（`autolearn = true`）
- **用途**：開啟後，Rspamd 會自動將**明確低分的正常信**學習為 Ham、將**高分垃圾信**學習為 Spam，無需管理員逐封手動餵入，隨收發量累積自動越學越準。
- **啟用方式**：建立或編輯 `/etc/rspamd/local.d/classifier-bayes.conf` 寫入：
  ```hcl
  autolearn = true;
  ```
  存檔後重啟容器（`docker restart mailserver`）即可生效（訓練資料會持久化於 Valkey / `mailserver_rspamd_var`）。

---

## ♻️ 6. 進站重複郵件去重機制（Message-ID Deduplication）

本專案內建 **進站重複郵件去重過濾器**（`/etc/rspamd/kafeiou.d/dedup.lua`），透過 Rspamd Prefilter（`DEDUP_MESSAGE_ID`）與本機 Valkey（Port `6379`）防止外部郵件伺服器異常重送或備援 MX 重複投遞造成收件匣出現重複信件。

### ⚙️ 運作原理與安全防呆
- **去重鍵值與時效**：以 `dedup:<收件人小寫信箱>:<Message-ID>` 寫入 Valkey（使用 `SET ... NX EX 86400`），預設於 **24 小時（86400 秒）** 內阻擋重複信件。
- **靜默丟棄（零退信）**：命中重複時回傳 Milter `discard`，直接靜默丟棄且不向寄件端發送退信通知，並跳過後續掃描節省資源。
- **多重防呆排除**：
  - 自動排除**已認證內部員工外寄**（`task:get_user()`）與**本機投遞**（無 IP、`127.0.0.1`、`::1`），避免影響系統通知與郵件收回防呆重投遞，同時相容前端區網 Mail Gateway / NAT 轉發進來的外部信件。
  - 自動排除**缺少 `Message-ID` 標頭**（Rspamd 預設回傳 `'undef'`）的郵件，避免誤殺設備告警信。
  - 僅於**單一收件人**時執行（`#rcpts == 1`），避免多人信件互相干擾。
  - **Fail-Open 保護**：若 Valkey 暫時斷線或逾時，自動放行信件，絕不漏信。

### 🔍 如何檢查與除錯
本專案使用 **Valkey** 並監聽標準埠 **`6379`**（指令為 `valkey-cli`，非 `redis-cli -p 7379`）：

```bash
# 1. 查詢目前去重中的所有 Key（推薦使用 --scan，線上信量大時不阻塞 Valkey）
docker exec -it mailserver valkey-cli --scan --pattern "dedup:*"

# （測試環境信量少時亦可使用 keys）
docker exec -it mailserver valkey-cli keys "dedup:*"

# 2. 查看某筆紀錄的剩餘阻擋時間（單位：秒）
docker exec -it mailserver valkey-cli TTL "dedup:<收件人信箱>:<Message-ID>"

# 3. 測試時手動刪除單筆紀錄（讓同一封信可重新進站測試）
docker exec -it mailserver valkey-cli DEL "dedup:<收件人信箱>:<Message-ID>"

# 4. 查看 Rspamd 重複信丟棄日誌
docker exec -it mailserver grep "Duplicate email discarded" /var/log/rspamd/rspamd.log
```

### 🔧 若不需要此功能，該如何關閉或調整？

#### 方法 A：透過 Lua 開關關閉或調整時間（推薦）
1. 編輯 `/etc/rspamd/kafeiou.d/dedup.lua`（位於容器掛載的 `/etc/rspamd` Volume 中）：
   ```lua
   local DEDUP_ENABLED = false  -- 改為 false 即可完全關閉去重
   local DEDUP_TTL     = 86400  -- 或依需求調整阻擋秒數（例如 3600 = 1 小時）
   ```
2. 重新啟動 Docker 容器使變更生效：
   ```bash
   docker restart mailserver
   ```

#### 方法 B：從啟動載入點移除
1. 編輯 `/etc/rspamd/rspamd.local.lua`，將載入行註解掉：
   ```lua
   -- pcall(dofile, "/etc/rspamd/kafeiou.d/dedup.lua")
   ```
2. 執行 `docker restart mailserver` 重新啟動容器套用變更。

---

## ⚡ 7. 管理員常用維運指令速查表

| 維運需求 | 終端機執行指令 |
| :--- | :--- |
| **重載 Rspamd 設定（免重啟）** | `docker exec -it mailserver rspamadm control reload` |
| **產生新密碼 Hash** | `docker exec -it mailserver rspamadm pw --encrypt -p '<新密碼>'` |
| **檢查設定檔語法正確性** | `docker exec -it mailserver rspamadm configtest` |
| **即時監看 Rspamd 掃描日誌** | `docker exec -it mailserver tail -f /var/log/rspamd/rspamd.log` |
| **查看 Rspamd 統計計數器** | `docker exec -it mailserver rspamc stat` |
| **手動掃描測試單封信件** | `docker exec -it mailserver rspamc symbols < /path/to/mail.eml` |
| **查詢 Valkey 去重快取清單** | `docker exec -it mailserver valkey-cli --scan --pattern "dedup:*"` |
| **手動重刷系統 SBOM 快取** | `docker exec -it mailserver python3 /usr/lib/dovecot/sieve-pipe/generate_sbom.py` |
| **多網域 DKIM 與隔離分流管理** | `docker exec -it mailserver maildomain list` / `maildomain add <domain>`（垃圾信依收件網域自動分流至各網域 `spam@<domain>`） |

---

## 📦 8. 系統 SBOM（軟體物料清單）外掛與安全更新查詢

本專案在 Rspamd Web 控制台內建了一套**受密碼保護的 SBOM（Software Bill of Materials）檢視外掛**，方便管理者隨時盤點容器內的 OS、核心郵件服務與所有 RPM 套件版本，並一鍵匯出標準清單進行 CVE 漏洞與安全更新檢查。

### 🔍 如何使用
1. 登入 Rspamd Web UI (`http://<伺服器IP>:11334`) 後，點選頂部導覽列的 **`SBOM`**（或直接開啟 `http://<伺服器IP>:11334/sbom.html`）。
2. **共用安全認證**：外掛會自動沿用 Rspamd Web UI 的登入密碼（未登入時會要求輸入 Rspamd Controller 密碼），透過 Rspamd 原生受密碼保護的 `/maps` 與 `/getmap` API 讀取 `/var/lib/rspamd/sbom-cache.json`，**絕不將系統套件版本暴露於免驗證的靜態檔案**。
3. **搜尋與匯出**：
   - 使用上方搜尋框即時檢索套件（例如輸入 `openssl`、`postfix`、`dovecot`、`rspamd`），符合的分類會自動展開。
   - 點選 **`Export CycloneDX 1.5 (JSON)`**：匯出含標準 `pkg:rpm/rocky/...` PURL 的 CycloneDX 1.5 檔案，可直接交由 **Trivy / Grype / Dependency-Track** 掃描是否需要安全更新。
   - 點選 **`Export CSV`**：匯出 Excel 相容清單供資安稽核存查。

### 🛡️ Rspamd 升級相容性保證
此 SBOM 外掛採**低侵入解耦設計**，未來透過 `dnf update` 或映像重建升級 Rspamd 時**不會受到影響**：
- **獨立前端頁面**：`/usr/share/rspamd/www/sbom.html` 為單檔零外部依賴頁面，不修改也不依賴 Rspamd 核心 JS。
- **官方穩定 API**：`/etc/rspamd/kafeiou.d/sbom_map.lua` 僅呼叫 Rspamd 跨版本穩定的官方 `rspamd_config:add_map` 與 `/getmap` 介面，並透過 `pcall` 載入，絕不會影響 Rspamd 主行程啟動。
- **自動修復導覽列**：即使 Rspamd RPM 升級覆蓋 `/usr/share/rspamd/www/index.html`，容器啟動時 `setup.sh` 會自動冪等補回 `SBOM` 導覽連結（且 `/sbom.html` 網址本身永遠可直接存取）。
