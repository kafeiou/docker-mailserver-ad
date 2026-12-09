# 🚀 独立部署指南：MailServer + LLDAP（无 Active Directory 环境专用）

🌐 **Language / 語言 / Ngôn ngữ**:  
[English](README.md) | [繁體中文](README.zh-TW.md) | [简体中文](README.zh-CN.md) | [Tiếng Việt](README.vi.md)

> 🔙 返回主说明文档：[../README.zh-CN.md](../README.zh-CN.md)

---

## 📌 适用场景
如果您**没有现成的 Microsoft Active Directory (AD) / 域控服务器**，但希望快速部署一套具备 **Postfix + Dovecot + Rspamd + ClamAV + 邮件撤回 + 配额管理** 的完整企业级邮件服务器，直接使用本目录即可一键部署。

本方案内置轻量级 **[LLDAP](https://github.com/lldap/lldap)**（仅约 20MB 内存，自带 SQLite 与现代化 Web 管理界面），并通过单一 `.env` 文件自动同步 `lldap` 与 `mailserver` 参数，让您直接从浏览器新增与管理邮箱账号密码。

---

## ⚡ 快速启动步骤

### 1. 创建并修改 `.env`
```bash
cd standalone-ldap
cp .env.example .env
vi .env
```

只需修改 `.env` 内的关键参数即可（`lldap` 与 `mailserver` 会自动同步读取，**无需修改 `docker-compose.yml`**）：

| 变量名称 | 说明 | 示例值 |
| :--- | :--- | :--- |
| `DOMAIN_NAME` / `HOST_NAME` | 邮件域名与主机名 | `example.com` / `mail.example.com` |
| `LDAP_BASE_DN` | 与域名对应的 Base DN | `dc=example,dc=com` |
| `LDAP_ADMIN_PASSWORD` | LLDAP Web 后台与 LDAP 绑定管理员密码 | `YourStrongPass123!` |
| `SPAM_EMAIL` | 垃圾邮件集中隔离邮箱 | `spam@example.com` |
| `LLDAP_JWT_SECRET` / `LLDAP_KEY_SEED` | 32 字符以上随机加密密钥（首次启动后请勿改动） | *(任意随机字符串)* |

### 2. 一键启动服务
```bash
docker compose up -d
```

### 3. 打开 Web 管理界面新增邮箱账号
1. 浏览器访问：`http://<服务器IP>:17170`
2. 使用管理员账号登录：
   - **Username**：`admin`（或您设置的 `LDAP_ADMIN_USER`）
   - **Password**：您设置的 `LDAP_ADMIN_PASSWORD`
3. 点击左侧 **「Users」** ➔ **「Create a user」** 新增邮件账号：
   - **User ID (`uid`)**：填写**纯小写账号**（例如 `john`，不可含 `@domain`；此即为收发信登录账号）。
   - **Email (`mail`)**：填写完整邮箱地址（例如 `john@example.com`）。
   - **Password**：设置该用户的登录密码。
4. **建立隔离邮箱账号**：请务必同步建立与 `SPAM_EMAIL` 相同的账号（例如 `User ID = spam`、`Email = spam@example.com`），供 Rspamd 存放隔离邮件。

---

## 🛠️ 进阶可选功能（LLDAP 自定义属性）
LLDAP 支持在 Web UI 左侧 **「User Schema」** 新增自定义属性，启用本系统的进阶功能：

- **首次登录母语欢迎信**：新增字符串属性 `preferredLanguage`（填入 `zh-CN`、`zh-TW`、`en`、`vi`、`ja` 等）。
- **限制仅能收发内部邮件**：新增字符串属性 `description`，于受限账号填入 `local_only`。

---

## 🔒 安全性提醒
- **LDAP 389 端口安全隔离**：`docker-compose.yml` 默认将 LDAP 仅绑定于 `127.0.0.1:389:3890`，外部网络无法探测 389 端口，仅供同主机 `mailserver` 通过 `HOST_IP=127.0.0.1` 访问。
- **保护 Web UI (Port 17170)**：生产环境建议通过防火墙限制 Port `17170` 仅允许局域网／VPN 访问，或置于 HTTPS 反向代理（Nginx / Caddy）之后。

---

## 🔐 可选：LDAPS (Port 636 TLS) 加密测试版
若想测试或启用 **LDAPS (Port 636)** 与 `ENABLE_LDAPS=true`（同时开放 `636:6360` 供局域网其他主机测试）：
```bash
docker compose -f docker-compose.ldaps.yml up -d
```
- 与 `mailserver` 共用宿主机 `/etc/letsencrypt/live/${HOST_NAME}/`：无证书时自动补发 10 年期 SHA-256 自签证书；日后改用正式 Let's Encrypt 证书时，LLDAP 与 MailServer 会自动共用新证书。
- 使用独立的 `mailserver_ldaps_*` Volumes，不与标准 389 版互相干扰。
