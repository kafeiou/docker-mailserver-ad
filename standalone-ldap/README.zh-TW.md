# 🚀 獨立部署指南：MailServer + LLDAP（無 Active Directory 環境專用）

🌐 **Language / 語言 / Ngôn ngữ**:  
[English](README.md) | [繁體中文](README.zh-TW.md) | [简体中文](README.zh-CN.md) | [Tiếng Việt](README.vi.md)

> 🔙 返回主說明文件：[../README.zh-TW.md](../README.zh-TW.md)

---

## 📌 適用情境
如果您**沒有現成的 Microsoft Active Directory (AD) / Domain Controller**，但想快速擁有一套具備 **Postfix + Dovecot + Rspamd + ClamAV + 郵件收回 + 配額管理** 的完整企業級郵件伺服器，直接使用本目錄即可一鍵部署。

本方案內建輕量級 **[LLDAP](https://github.com/lldap/lldap)**（僅約 20MB 記憶體，內建 SQLite 與現代化 Web 管理介面），並透過單一 `.env` 檔自動同步 `lldap` 與 `mailserver` 參數，讓您直接從瀏覽器新增與管理信箱帳號密碼。

---

## ⚡ 快速啟動步驟

### 1. 建立並修改 `.env`
```bash
cd standalone-ldap
cp .env.example .env
vi .env
```

只需修改 `.env` 內的關鍵參數即可（`lldap` 與 `mailserver` 會自動同步讀取，**無需修改 `docker-compose.yml`**）：

| 變數名稱 | 說明 | 範例值 |
| :--- | :--- | :--- |
| `DOMAIN_NAME` / `HOST_NAME` | 郵件網域與主機名稱 | `example.com` / `mail.example.com` |
| `LDAP_BASE_DN` | 與網域對應的 Base DN | `dc=example,dc=com` |
| `LDAP_ADMIN_PASSWORD` | LLDAP Web 後台與 LDAP 綁定管理員密碼 | `YourStrongPass123!` |
| `SPAM_EMAIL` | 垃圾郵件集中隔離信箱 | `spam@example.com` |
| `LLDAP_JWT_SECRET` / `LLDAP_KEY_SEED` | 32 字元以上隨機加密金鑰（首次啟動後請勿更動） | *(任意隨機字串)* |

### 2. 一鍵啟動服務
```bash
docker compose up -d
```

### 3. 開啟 Web 管理介面新增信箱帳號
1. 瀏覽器開啟：`http://<伺服器IP>:17170`
2. 使用管理員帳號登入：
   - **Username**：`admin`（或您設定的 `LDAP_ADMIN_USER`）
   - **Password**：您設定的 `LDAP_ADMIN_PASSWORD`
3. 點選左側 **「Users」** ➔ **「Create a user」** 新增郵件帳號：
   - **User ID (`uid`)**：填寫**純小寫帳號**（例如 `john`，不可含 `@domain`；此即為收發信登入帳號）。
   - **Email (`mail`)**：填寫完整信箱地址（例如 `john@example.com`）。
   - **Password**：設定該使用者的登入密碼。
4. **建立隔離信箱帳號**：請務必同步建立與 `SPAM_EMAIL` 相同的帳號（例如 `User ID = spam`、`Email = spam@example.com`），供 Rspamd 存放隔離郵件。

---

## 🛠️ 進階選用功能（LLDAP 自訂屬性）
LLDAP 支援在 Web UI 左側 **「User Schema」** 新增自訂屬性，啟用本系統的進階功能：

- **首次登入母語歡迎信**：新增字串屬性 `preferredLanguage`（填入 `zh-TW`、`zh-CN`、`en`、`vi`、`ja` 等）。
- **限制僅能收發內部信件**：新增字串屬性 `description`，於受限帳號填入 `local_only`。

---

## 🔒 安全性提醒
- **LDAP Port 389 安全隔離**：`docker-compose.yml` 預設將 LDAP 僅綁定於 `127.0.0.1:389:3890`，外部網路無法直接探測 389 埠，僅供同主機 `mailserver` 透過 `HOST_IP=127.0.0.1` 存取。
- **保護 Web UI (Port 17170)**：正式環境建議透過防火牆限制 Port `17170` 僅允許區網／VPN 存取，或掛載於 HTTPS 反向代理（Nginx / Caddy）之後。

---

## 🔐 選用：LDAPS (Port 636 TLS) 加密測試版
若想測試或啟用 **LDAPS (Port 636)** 與 `ENABLE_LDAPS=true`（同時開放 `636:6360` 供區網其他主機測試）：
```bash
docker compose -f docker-compose.ldaps.yml up -d
```
- 與 `mailserver` 共用宿主機 `/etc/letsencrypt/live/${HOST_NAME}/`：無憑證時自動補發 10 年期 SHA-256 自簽憑證；日後改用正式 Let's Encrypt 憑證時，LLDAP 與 MailServer 會自動共用新憑證。
- 使用獨立的 `mailserver_ldaps_*` Volumes，不與標準 389 版互相干擾。
