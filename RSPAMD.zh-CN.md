# 🛡️ Rspamd 邮件安全防护与 Web 控制台运维指南

本专案深度整合了高性能的 **Rspamd 邮件过滤引擎**、**ClamAV 防病毒扫描**、**多维度黑白名单**、**危险附件深度解包** 与 **零退信安全隔离（`SPAM_EMAIL`）** 机制，为企业邮件服务器提供全方位的安全防护。

---

## 🏛️ 1. 系统过滤架构与运作流程

```mermaid
graph TD
    Sender["外部发件人 / 客户端"] -->|"SMTP :25/:465/:587"| Postfix["Postfix MTA"]
    Postfix -->|"Milter 串流分析"| Rspamd["Rspamd 核心引擎 (:11334)"]
    
    subgraph Analysis ["多维度安全检验"]
        Rspamd -->|"协议与来源检验"| Proto["SPF / DKIM / DMARC / MX Check / Phishing"]
        Rspamd -->|"名册与规则过滤"| Maps["白名单 / 黑名单 / 关键字 / 危险附件"]
        Rspamd -->|"防病毒扫描 (:3310 socket)"| ClamAV["ClamAV 恶意程序扫描"]
        Rspamd -->|"统计与学习"| Bayes["Valkey/Redis 贝叶斯神经网络"]
    end
    
    Analysis --> Score{"评分与动作判定"}
    
    Score -->|评分 < 8 分| Clean["【正常信件】允许通过 ➔ 派送至用户 Maildir 收件箱"]
    Score -->|评分 8 ~ 14.9 分| TagSubject["【可疑信件】rewrite_subject 加上标记 ➔ 收件箱"]
    Score -->|add_header 默认 15 ~ 29.9 分| UserJunk["【中度垃圾信】Sieve 双份分流 ➔ 用户 Junk (30天自清) + 抄送 SPAM_EMAIL"]
    Score -->|reject 默认 ≧ 30 分| Quarantine["【高分垃圾信】quarantine_redirect.lua 转零退信 ➔ 仅导向 SPAM_EMAIL (不进用户邮箱)"]
```

> 💡 上述分数门槛皆可在 Rspamd Web UI 的 **「Configuration」➔「Actions」** 随时动态调整并实时生效（免改代码、免重启容器）。

---

## 🌐 2. Web 控制台与管理员登录

Rspamd 内置现代化 Web 控制台，提供实时流量统计、过滤规则在线调整、黑白名单管理与扫描学习等功能。

### 🔑 登录信息与网址
- **Web UI 网址**：`http://<服务器IP>:11334`
  > 💡 **备注**：若宿主机前端配置了反向代理（如 Nginx、Proxmox Mail Gateway 或 Apache SSL 证书），亦可通过 `https://<域名>:11334` 或指定子路径访问。
- **默认管理员密码**：**`kafeiou.pw`**

---

### 🔒 修改 Web 控制台密码教学

如需修改默认管理员密码，请在宿主机执行以下步骤：

#### 步骤 1：生成新密码加密哈希（Hash）
```bash
docker exec -it mailserver rspamadm pw --encrypt -p '您的新密码'
```
*执行后会输出一段加密字符串，例如：`$2$tmssocwxeoue5888d64preqqkn5sx733$om8jyy4agf9qff5rdcmkk4t6hk4nzhrnyd51eo14fqqtmaq1suey`*

#### 步骤 2：更新配置文件
编辑宿主机持久化挂载的 `mailserver_rspamd_conf` 目录中的 `local.d/worker-controller.inc`：
```ini
password = "$2$您的加密哈希字符串";
bind_socket = "0.0.0.0:11334";
```

#### 步骤 3：即时重载生效（免重启容器）
```bash
docker exec -it mailserver rspamadm control reload
```

---

## 📦 3. 零退信与 `SPAM_EMAIL` 安全隔离救援机制

传统邮件服务器判定垃圾邮件时若直接返回 `5xx Reject`（拒收退信），容易引发两大弊端：
1. **攻击者探测**：垃圾发信者可借由退信状态确认企业账号是否存在。
2. **重要商务邮件遗失**：若客户的重要询价邮件因 SPF 设置不良而被误判，将直接遭到拒收而无从找回。

### 🛡️ 专案防护机制：
1. **不拒收（Zero-Bounce）**：在 [`actions.conf`](rspamd/local.d/actions.conf) 中将 `reject` 设为 `null`，评分达 15 分以上时一律执行 `add_header`（注入 `X-Spam: YES` 与 `X-Rspamd-Action: add header`）。
2. **自动转送隔离**：Postfix 通过 [`milter_header_checks`](postfix_config/milter_header_checks) 拦截垃圾邮件标头，自动重定向（`REDIRECT`）至环境变量指定的 **`SPAM_EMAIL`**（如 `spam@kafeiou.pw`，默认值为 `postmaster`）。

---

### 🎣 网管如何从隔离邮箱找回误判邮件？

若用户反馈未收到客户邮件，管理员可通过以下简单直观的方式救援：

1. **打开邮件客户端**：使用 Thunderbird、Outlook 或 Webmail 登录 **`SPAM_EMAIL`** 专属邮箱（例如 `spam@kafeiou.pw`）。
2. **搜索与辨识**：
   - 隔离邮件标头会清晰注明：
     - `X-Spam: YES`
     - `X-Rspamd-Action: add header`
     - `X-Quarantine-Reason: High spam score`
3. **一键救回**：在邮件客户端中直接将该邮件 **「转发 (Forward)」** 或 **「重新发送 (Resend)」** 给原收件同仁，业务零中断！

---

## 📑 4. 黑白名单与过滤名册维护 (Web UI 在线管理)

本项目将所有自定义规则（黑白名单、正则规则、危险后缀名与隔离重定向）收敛至专属的 `/etc/rspamd/kafeiou.d/` 目录，并通过低侵入性的 `.include` 与原生 `rspamd.local.lua` 进行解耦加载：
- **`kafeiou_multimap.conf`**：定义本地黑白名单、主题过滤与危险附件，由 `local.d/multimap.conf` 自动引入。
- **`kafeiou_groups.conf`**：注册所有自定义规则的 Symbol 群组、默认分数与说明（含对应名册文件名），由 `local.d/groups.conf` 自动引入，让管理员能直接在 Web UI **Symbols** 分页搜索并在线调整分数。
- **`kafeiou_spf.conf`**：定义 SPF 例外 IP 白名单，由 `local.d/spf.conf` 自动引入。
- **`kafeiou_regexp.conf`**：定义自定义正则过滤规则，由 `local.d/regexp.conf` 自动引入。
- **`quarantine_redirect.lua`**：隔离重定向过滤器，由 `/etc/rspamd/rspamd.local.lua` 于启动时安全加载。
- **清理冗余文件**：原 `local.d/` 中的 `ratelimit.conf`（已于 `redis.conf` 禁用）、`greylist-whitelist-domains.inc`（空文件）、`mx_check.conf` 及 `phishing.conf`（遵循上游默认值）已全数清理。

管理员无需手动登录服务器修改文本文件，亦可直接通过 **Rspamd Web 控制台** 进行可视化在线管理：

1. 登录 `http://<服务器IP>:11334`。
2. 点击顶部导航栏的 **「Configuration」➔「Maps」** 分页。
3. 点击对应的名册即可在线新增、删除或修改，**保存后系统实时自动生效**！

---

### 🎚️ 自定义名册与 Symbols 在线调分 (`Symbols` 分页)

所有自定义名册规则均已通过 `kafeiou_groups.conf` 注册于群组 **`kafeiou_custom`**（以及 `local.d/multimap.conf` 的 5 条 AHBL 规则于群组 **`ahbl_custom`**）。

**如何于 Web UI 搜索并调整分数：**
1. 点击顶部导航栏的 **「Symbols」** 分页。
2. 在搜索框输入 **`kafeiou_custom`**、**`ahbl_custom`**、任一 **Symbol 名称**，或直接输入 **名册文件名**（例如 `blacklist.inc`、`bad_extensions.map`）。
3. 直接修改右侧分数并按 **Save**，变更会自动持久化至 `/var/lib/rspamd/rspamd_dynamic` 并**实时生效**（无需重启容器）。

#### `kafeiou_custom` 自定义名册对照表（`/etc/rspamd/kafeiou.d/`）

| 分类 | Symbol 名称 | 对应名册文件 | 默认分数 | 说明 |
| :--- | :--- | :--- | :---: | :--- |
| **白名单** | `LOCAL_WL_DOMAIN` | `local_wl_domain.inc` | `-10.0` | 信任发件域名白名单 |
| **白名单** | `LOCAL_WL_FROM` | `local_wl_from.inc` | `-10.0` | 信任发件人 Email 白名单 |
| **白名单** | `LOCAL_WL_IP` | `local_wl_ip.inc` | `-10.0` | 信任来源 IP / CIDR 白名单 |
| **黑名单** | `CUSTOM_BLOCK_HEADER` | `blacklist.inc` | `40.0` | 封锁发件标头域名黑名单（支持 Regex） |
| **黑名单** | `LOCAL_BL_FROM` | `local_bl_from.map.inc` | `15.0` | 发件人 Email 黑名单（支持 Regex） |
| **黑名单** | `LOCAL_BL_IP` | `local_bl_ip.map.inc` | `15.0` | 来源 IP / CIDR 黑名单（纯 IP/CIDR，不支持 Regex） |
| **黑名单** | `LOCAL_BL_RCPT` | `local_bl_rcpt.map.inc` | `15.0` | 收件人 Email 黑名单（支持 Regex） |
| **主题过滤** | `W_SPAM_SUBJECT` | `w_spam_subject.inc` | `2.0` | 主题关键字过滤清单 1（支持 Regex） |
| **主题过滤** | `W_SPAM_SUBJECT_2` | `w_spam_subject_2.inc` | `2.0` | 主题关键字过滤清单 2（支持 Regex） |
| **主题过滤** | `W_SPAM_SUBJECT_DENY` | `w_spam_subject_deny.inc` | `100.0` | 主题强制封锁清单（支持 Regex） |
| **正文过滤** | `W_CONTENT_SPAM_TEXT` | `content_keywords.map` | `10.0` | 正文垃圾关键字过滤（支持 Regex） |
| **危险附件** | `BAD_ATTACHMENT` | `bad_extensions.map` | `15.0` | 危险后缀名附件检测 |
| **危险附件** | `BAD_ARCHIVE_ATTACHMENT` | `bad_extensions.map` | `15.0` | 压缩包内含危险后缀名检测 |

> 💡 **补充（`ahbl_custom` 群组）**：`local.d/multimap.conf` 内置的 5 条 AHBL 规则（`AHBL_SPAMSIGNS_BODY`、`AHBL_SPAMSIGNS_CS`、`AHBL_BADREP_DOMAINS_URL`、`AHBL_SPAMSIGNS_SUBJECT`、`AHBL_SPAMEMAIL_FROM`，对应 `/etc/rspamd/local.d/ahbl/`）亦已一并注册，可直接在 **Symbols** 分页搜索 `ahbl_custom` 调整分数。

---

### 📋 常见名册与规则实战范例：

#### ① 域名白名单 (`LOCAL_WL_DOMAIN`)
- **名册路径**：`$CONFDIR/kafeiou.d/local_wl_domain.inc`
- **效果**：来自此域名的所有邮件免受垃圾邮件评分干扰。
- **范例内容**：
  ```text
  google.com
  microsoft.com
  smile.taipei
  important-partner.com.tw
  ```

#### ② 发件人 Email 白名单 (`LOCAL_WL_FROM`)
- **名册路径**：`$CONFDIR/kafeiou.d/local_wl_from.inc`
- **效果**：精准放行指定外部 VIP 或合作伙伴邮箱。
- **范例内容**：
  ```text
  boss@partner-company.com
  vip-service@bank.com.tw
  ```

#### ③ 来源 IP / 网段白名单 (`LOCAL_WL_IP`)
- **名册路径**：`$CONFDIR/kafeiou.d/local_wl_ip.inc`
- **效果**：放行公司内部网段、分公司固定 IP 或特定中继主机。
- **范例内容**：
  ```text
  10.192.130.0/24
  192.168.1.100
  203.0.113.50
  ```

#### ④ 域名黑名单 (`CUSTOM_BLOCK_HEADER`)
- **名册路径**：`$CONFDIR/kafeiou.d/blacklist.inc`
- **效果**：命中直接给予 **+40.0 分** 高分，立即触发转送至隔离邮箱。
- **范例内容**：
  ```text
  phishing-scam.xyz
  spammer-network.top
  ```

#### ⑤ 恶意发件人黑名单 (`LOCAL_BL_FROM`)
- **名册路径**：`$CONFDIR/kafeiou.d/local_bl_from.map.inc`
- **范例内容**：
  ```text
  service@fake-bank-alert.com
  lottery-winner@promo.net
  ```

#### ⑥ 主旨绝对阻挡规则 (`W_SPAM_SUBJECT_DENY`)
- **名册路径**：`$CONFDIR/kafeiou.d/w_spam_subject_deny.inc`
- **效果**：支持正则表达式（Regex），命中直接给予 **+100.0 分** 绝对隔离！
- **范例内容**：
  ```text
  /线上百家乐/i
  /发票中奖通知.*请点击/i
  /Bitcoin.*Transfer.*Claim/i
  /急件.*汇款.*确认/i
  ```

#### ⑦ 正文关键字特征 (`W_CONTENT_SPAM_TEXT`)
- **名册路径**：`$CONFDIR/kafeiou.d/content_keywords.map`
- **范例内容**：
  ```text
  /兼职日领/i
  /点此领取政府补贴/i
  /Your account has been suspended.*click here/i
  ```

#### ⑧ 危险附件后缀名拦截 (`BAD_ATTACHMENT` / `BAD_ARCHIVE_ATTACHMENT`)
- **名册路径**：`$CONFDIR/kafeiou.d/bad_extensions.map`
- **效果**：阻挡直接夹带或**藏在 ZIP/RAR 压缩包内部**的恶意可执行文件（命中 +15.0 分）。
- **默认阻挡清单**：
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

## 🧠 5. ClamAV 防病毒扫描与贝叶斯学习（Bayes Learning）

### 🦠 ClamAV 防病毒整合
- Rspamd 通过本地 Socket `/var/run/clamd.scan/clamd.sock` 自动将所有邮件附件送交 ClamAV 进行木马与恶意程序扫描。
- 若附件查出病毒，将自动标记并依策略进行重写或隔离处理。

### 📚 贝叶斯分类器（Bayesian Classifier）训练与自动学习
Rspamd 内置统计学习能力，记忆正常邮件（Ham）与垃圾邮件（Spam）的词汇特征：

> 💡 **启动门槛提醒**：默认需至少学满 **200 封 Ham + 200 封 Spam**（`min_learns = 200`）才会正式开始打分（`BAYES_SPAM` / `BAYES_HAM`）。可用 `docker exec -it mailserver rspamc stat | grep -iE "learned|bayes"` 查看目前已学习数量。

#### 方法 A：通过 Web 控制台「Scan / Learn」界面
1. 进入 Web 控制台的 **「Scan / Learn」** 分页，粘贴邮件**完整源码（含头部 Header）**。
2. 按需点击按钮：
   - **Scan message**：纯试算分数与命中规则（**不会学习**，适合查误判原因）。
   - **Upload Ham (Learn Ham)**：正常邮件被误判时，教它这是正常邮件。
   - **Upload Spam (Learn Spam)**：遇到漏网之鱼时，教它这是垃圾邮件。

#### 方法 B：通过命令行整个目录批量训练（快速突破 200 封）
```bash
# 批量训练正常邮件 (Ham)：直接指向干净的员工收件箱目录
docker exec -it mailserver rspamc learn_ham /home/vmail/<user@domain>/Maildir/cur/

# 批量训练垃圾邮件 (Spam)：直接指向确认无误判的隔离邮箱目录
docker exec -it mailserver rspamc learn_spam /home/vmail/<SPAM_EMAIL>/Maildir/cur/
```

#### 方法 C：启用全自动学习（`autolearn = true`）
- **用途**：开启后，Rspamd 会自动将**明确低分的正常邮件**学习为 Ham、将**高分垃圾邮件**学习为 Spam，无需管理员逐封手动导入，随收发量累积自动越学越准。
- **启用方式**：新建或编辑 `/etc/rspamd/local.d/classifier-bayes.conf` 写入：
  ```hcl
  autolearn = true;
  ```
  保存后重启容器（`docker restart mailserver`）即可生效（训练数据持久化于 Valkey / `mailserver_rspamd_var`）。

---

## ♻️ 6. 进站重复邮件去重机制（Message-ID Deduplication）

本项目内置 **进站重复邮件去重过滤器**（`/etc/rspamd/kafeiou.d/dedup.lua`），通过 Rspamd Prefilter（`DEDUP_MESSAGE_ID`）与本地 Valkey（Port `6379`）防止外部邮件服务器异常重发或备用 MX 重复投递导致收件箱出现重复邮件。

### ⚙️ 工作原理与安全防呆
- **去重键值与时效**：以 `dedup:<收件人小写邮箱>:<Message-ID>` 写入 Valkey（使用 `SET ... NX EX 86400`），默认在 **24 小时（86400 秒）** 内拦截重复邮件。
- **静默丢弃（零退信）**：命中重复时返回 Milter `discard`，直接静默丢弃且不向发件端发送退信通知，并跳过后续扫描以节省资源。
- **多重防呆排除**：
  - 自动排除**已认证内部员工外发**（`task:get_user()`）与**本机投递**（无 IP、`127.0.0.1`、`::1`），避免影响系统通知与邮件撤回防呆重投递，同时兼容前端局域网 Mail Gateway / NAT 转发进来的外部邮件。
  - 自动排除**缺少 `Message-ID` 头部**（Rspamd 默认返回 `'undef'`）的邮件，避免误杀设备告警邮件。
  - 仅在**单一收件人**时执行（`#rcpts == 1`），避免多人邮件互相干扰。
  - **Fail-Open 保护**：若 Valkey 暂时断线或超时，自动放行邮件，绝不漏信。

### 🔍 如何检查与排错
本项目使用 **Valkey** 并监听标准端口 **`6379`**（命令为 `valkey-cli`，非 `redis-cli -p 7379`）：

```bash
# 1. 查询当前去重中的所有 Key（推荐使用 --scan，线上邮件量大时不阻塞 Valkey）
docker exec -it mailserver valkey-cli --scan --pattern "dedup:*"

# （测试环境邮件量少时亦可使用 keys）
docker exec -it mailserver valkey-cli keys "dedup:*"

# 2. 查看某条记录的剩余拦截时间（单位：秒）
docker exec -it mailserver valkey-cli TTL "dedup:<收件人邮箱>:<Message-ID>"

# 3. 测试时手动删除单条记录（让同一封邮件可重新进站测试）
docker exec -it mailserver valkey-cli DEL "dedup:<收件人邮箱>:<Message-ID>"

# 4. 查看 Rspamd 重复邮件丢弃日志
docker exec -it mailserver grep "Duplicate email discarded" /var/log/rspamd/rspamd.log
```

### 🔧 若不需要此功能，该如何关闭或调整？

#### 方法 A：通过 Lua 开关关闭或调整时间（推荐）
1. 编辑 `/etc/rspamd/kafeiou.d/dedup.lua`（位于容器挂载的 `/etc/rspamd` Volume 中）：
   ```lua
   local DEDUP_ENABLED = false  -- 改为 false 即可完全关闭去重
   local DEDUP_TTL     = 86400  -- 或按需调整拦截秒数（例如 3600 = 1 小时）
   ```
2. 重新启动 Docker 容器使变更生效：
   ```bash
   docker restart mailserver
   ```

#### 方法 B：从启动加载点移除
1. 编辑 `/etc/rspamd/rspamd.local.lua`，将加载行注释掉：
   ```lua
   -- pcall(dofile, "/etc/rspamd/kafeiou.d/dedup.lua")
   ```
2. 执行 `docker restart mailserver` 重新启动容器应用变更。

---

## ⚡ 7. 管理员常用运维指令速查表

| 运维需求 | 终端执行指令 |
| :--- | :--- |
| **重载 Rspamd 配置（免重启）** | `docker exec -it mailserver rspamadm control reload` |
| **生成新密码 Hash** | `docker exec -it mailserver rspamadm pw --encrypt -p '<新密码>'` |
| **检查配置文件语法正确性** | `docker exec -it mailserver rspamadm configtest` |
| **实时查看 Rspamd 扫描日志** | `docker exec -it mailserver tail -f /var/log/rspamd/rspamd.log` |
| **查看 Rspamd 统计计数器** | `docker exec -it mailserver rspamc stat` |
| **手动扫描测试单封邮件** | `docker exec -it mailserver rspamc symbols < /path/to/mail.eml` |
| **查询 Valkey 去重缓存列表** | `docker exec -it mailserver valkey-cli --scan --pattern "dedup:*"` |
| **手动重刷系统 SBOM 缓存** | `docker exec -it mailserver python3 /usr/lib/dovecot/sieve-pipe/generate_sbom.py` |
| **多域名 DKIM 与隔离分流管理** | `docker exec -it mailserver maildomain list` / `maildomain add <domain>`（垃圾邮件按收件域名自动分流至各域名 `spam@<domain>`） |

---

## 📦 8. 系统 SBOM（软件物料清单）插件与安全更新查询

本项目在 Rspamd Web 控制台内置了一套**受密码保护的 SBOM（Software Bill of Materials）查看插件**，方便管理员随时盘点容器内的 OS、核心邮件服务与所有 RPM 软件包版本，并一键导出标准清单用于 CVE 漏洞与安全更新排查。

### 🔍 如何使用
1. 登录 Rspamd Web UI (`http://<服务器IP>:11334`) 后，点击顶部导航栏的 **`SBOM`**（或直接访问 `http://<服务器IP>:11334/sbom.html`）。
2. **共用安全认证**：插件会自动沿用 Rspamd Web UI 的登录密码（未登录时会提示输入 Rspamd Controller 密码），通过 Rspamd 原生受密码保护的 `/maps` 与 `/getmap` API 读取 `/var/lib/rspamd/sbom-cache.json`，**绝不将系统软件包版本暴露于免认证静态文件**。
3. **搜索与导出**：
   - 使用顶部搜索框实时检索软件包（例如输入 `openssl`、`postfix`、`dovecot`、`rspamd`），匹配的分类会自动展开。
   - 点击 **`Export CycloneDX 1.5 (JSON)`**：导出含标准 `pkg:rpm/rocky/...` PURL 的 CycloneDX 1.5 文件，可直接交由 **Trivy / Grype / Dependency-Track** 扫描是否需要安全更新。
   - 点击 **`Export CSV`**：导出 Excel 兼容表格供安全审计留档。

### 🛡️ Rspamd 升级兼容性保证
此 SBOM 插件采用**低侵入解耦设计**，未来通过 `dnf update` 或重建镜像升级 Rspamd 时**不会受到影响**：
- **独立前端页面**：`/usr/share/rspamd/www/sbom.html` 为单文件零外部依赖页面，不修改也不依赖 Rspamd 核心 JS。
- **官方稳定 API**：`/etc/rspamd/kafeiou.d/sbom_map.lua` 仅调用 Rspamd 跨版本稳定的官方 `rspamd_config:add_map` 与 `/getmap` 接口，并通过 `pcall` 安全加载，绝不影响 Rspamd 主进程启动。
- **自动恢复导航栏**：即使 Rspamd RPM 升级覆盖 `/usr/share/rspamd/www/index.html`，容器启动时 `setup.sh` 会自动幂等补回 `SBOM` 导航链接（且 `/sbom.html` 地址本身始终可直接访问）。
