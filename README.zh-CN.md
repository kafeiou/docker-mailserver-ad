# Docker-MailServer-AD

🌐 **Language / 語言 / Ngôn ngữ**:  
[English](README.md) | [繁體中文](README.zh-TW.md) | [简体中文](README.zh-CN.md) | [Tiếng Việt](README.vi.md)

---

## 📌 项目简介
这是一个功能完整且经过整合的 Postfix 邮件服务器 Docker 容器，具备 Microsoft Active Directory (LDAP) 账号后端认证、Rspamd 垃圾邮件过滤、ClamAV 病毒扫描、OpenDKIM 数字签名以及邮箱配额 (Quota) 管理支持。

- **GitHub 项目库**: [https://github.com/kafeiou/docker-mailserver-ad](https://github.com/kafeiou/docker-mailserver-ad)
- **在线配置生成器**: [https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html](https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html)
- **系统架构与运维指南**: [ARCHITECTURE.zh-CN.md](ARCHITECTURE.zh-CN.md) | [在线互动架构图](https://kafeiou.github.io/docker-mailserver-ad/architecture.html)
- **Rspamd 安全防护与 Web 控制台指南**: [RSPAMD.zh-CN.md](RSPAMD.zh-CN.md) | [在线互动指南](https://kafeiou.github.io/docker-mailserver-ad/rspamd.html)
- **无 AD 独立部署版（内置 LLDAP Web 账号管理）**: [standalone-ldap/README.zh-CN.md](standalone-ldap/README.zh-CN.md)

---

## 🚀 主要特性
- **账号与邮箱可独立分离**：登录账号名称必须为纯账号/工号（`sAMAccountName` / `uid`，例如：账号 `520001`，邮箱 `william@smile.taipei`），严格禁止使用含 `@域名` 或 Email 地址登录。
- **Active Directory / OpenLDAP 认证**：默认采用标准 Port 389，支持配置 `ENABLE_LDAPS=true` 切换为 Port 636 (LDAPS TLS 加密)，兼容 Windows Server 2008R2~2025、NethServer 8+、群晖 AD 与 OpenLDAP。若没有 Microsoft Active Directory 服务器，建议可安装 **[NethServer 8（或以上版本）](https://www.nethserver.org/)** 替代（或使用 [standalone-ldap/](standalone-ldap/README.zh-CN.md)）。
- **Postfix 邮件传输代理 (MTA)**。
- **Dovecot IMAP / POP3 / LMTP 服务器**。
- **Email 驱动智能自动回复 (Auto-Reply / Vacation)**：支持通过传统邮件指令或局域网独立 GPU Ollama 本地端 AI 口语设置休假/销假（支持简中、繁中、越文、英文），无 Webmail 亦可轻松使用。
- **OpenDKIM**：邮件数字签名与验证。
- **Rspamd**：高性能垃圾邮件过滤引擎与 Web 控制台。
- **ClamAV**：内置防病毒扫描。
- **邮箱配额限制 (Quota)**：默认 50GB（系统一律启用，超过 95% 时自动发送预警通知，可灵活调整）。
- **新账号首次登录欢迎信 (First-Login Localized Welcome Email)**：新进员工首次以收信软件（Outlook、Thunderbird、iOS、Android）连接时，系统自动依据 Active Directory 的 `preferredLanguage` 属性（支持简中、繁中、英文、越文、法文、德文、日文、西文，保底英文）将包含服务器参数、动态容量配额与设置教学的专属欢迎信投递至收件箱。

---

## 🔌 支持协议与端口 (Ports)

| 通信协议 | 端口 (Port) | 加密方式 |
| :--- | :--- | :--- |
| **SMTP** | `25` | 明文 / STARTTLS |
| **SMTPS** | `465` | SSL/TLS |
| **Submission** | `587` | STARTTLS |
| **POP3** | `110` | 明文 / STARTTLS |
| **POP3S** | `995` | SSL/TLS |
| **IMAP** | `143` | 明文 / STARTTLS |
| **IMAPS** | `993` | SSL/TLS |
| **ManageSieve** | `4190` | TLS |
| **Rspamd Web UI** | `11334` | HTTP (建议配合反向代理使用) |

---

## ⚙️ 快速开始

### 方式一：使用在线生成器（强烈推荐）
访问 [在线配置生成器 (Online Generator)](https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html)，可以在浏览器中图形化填写并一键生成 `docker-compose.yaml` 或 `docker run` 命令。

---

### 方式二：使用 Docker Compose (`docker-compose.yaml`)

1. 创建 `docker-compose.yaml` 文件：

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
      # - OLLAMA_HOST=http://192.168.1.100:11434  # 局域网独立 GPU Ollama 服务器 (支持 4 语系口语请假)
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

2. 启动服务：
```bash
docker compose up -d
```

---

## 👤 内置本地账号（`postmaster` / `spam`）与 `localuser` 管理命令

容器首次启动会**自动创建两个内置本地系统邮箱**（完全独立于 AD/LDAP，即使 AD 有同名账号也一律优先使用内置本地账号，**无需再到 AD/LDAP 手动创建 `spam` 账号**）：
- **`postmaster@test.com`**：系统管理邮箱（`abuse@`、`mailer-daemon@` 自动转发至此，且每月 2 号自动将上月 `maillog` 与 `secure` 压缩为 `.bz2` 发送至此）。
- **`spam@test.com`**：Rspamd 垃圾邮件隔离专属邮箱。

### 获取初始随机密码
首次启动时会各自生成 16 位高强度随机密码，**仅打印在 Docker 日志一次**（硬盘不留明文密码文件）：
```bash
docker logs mailserver | grep -A 8 "INITIAL BUILT-IN LOCAL ACCOUNTS"
```

### 本地账号管理命令 (`localuser`)
本地登录账号与 Email 地址**完全解耦**（与 AD `sAMAccountName` / `mail` 一致，例如以短账号 `postmaster` 登录 `postmaster@test.com`、以 `spam` 登录 `spam@test.com`）：
```bash
# 修改密码（以登录短账号指定；若日后忘记或 docker logs 已清空，直接重置即可）
docker exec -it mailserver localuser passwd postmaster
docker exec -it mailserver localuser passwd spam

# 额外新增自定义本地账号（登录账号与 Email 可不同，即使 AD 维护中也能正常收发）
docker exec -it mailserver localuser add sysadmin billing@test.com

# 列出或删除自定义本地账号（内置 postmaster / spam 受保护禁止删除）
docker exec -it mailserver localuser list
docker exec -it mailserver localuser del sysadmin
```
> 💡 **纯本地模式（无 LDAP）**：若将环境变量 `HOST_IP` 留空，容器会自动禁用 Postfix / Dovecot 的 LDAP 查询，完全通过 `localuser` 管理的本地账号独立运行。

---

## 🌐 多域名管理 (`maildomain` 命令)

若需要在同一台服务器承载多个邮件域名，所有域名共用主域名的 `HOST_NAME` 与单一 TLS 证书（零 SNI 维护负担），并通过内置 **`maildomain`** 命令一键完成各域名独立的 **2048-bit OpenDKIM / Rspamd 签名密钥**、**`postmaster_<域名>`**（`postmaster@` + `abuse@`）与 **`spam_<域名>`**（按域名分流隔离邮箱）：

```bash
# 列出所有托管域名（自动接管既有单域名配置为 PRIMARY）
docker exec -it mailserver maildomain list

# 新增附属域名（自动完成 Postfix/OpenDKIM/Rspamd 配置、创建 postmaster/spam 并打印 DNS 记录）
docker exec -it mailserver maildomain add test2.com

# 查询主域名（不带参数）或任一附属域名的完整 DNS 记录（MX、SPF、DKIM TXT、DMARC）
docker exec -it mailserver maildomain dkim
docker exec -it mailserver maildomain dkim test2.com

# 审计本地配置一致性与实时 DNS 解析状态
docker exec -it mailserver maildomain check

# 移除附属域名（保留 /home/vmail 邮件文件；主域名受保护禁止删除）
docker exec -it mailserver maildomain del test2.com
```

---

## 🛠️ 本地构建镜像
```bash
git clone https://github.com/kafeiou/docker-mailserver-ad.git
cd docker-mailserver-ad
docker build -t kafeiou/docker-mailserver-ad:latest --no-cache .
```
