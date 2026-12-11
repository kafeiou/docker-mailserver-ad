# Docker-MailServer-AD

🌐 **Language / 語言 / Ngôn ngữ**:  
[English](README.md) | [繁體中文](README.zh-TW.md) | [简体中文](README.zh-CN.md) | [Tiếng Việt](README.vi.md)

---

## 📌 Giới thiệu dự án
Đây là container Docker máy chủ Email Postfix hoàn chỉnh và tích hợp sẵn, hỗ trợ xác thực tài khoản qua Microsoft Active Directory (LDAP), bộ lọc thư rác Rspamd, quét virus ClamAV, chữ ký số OpenDKIM và quản lý hạn ngạch hòm thư (Quota).

- **Kho lưu trữ GitHub**: [https://github.com/kafeiou/docker-mailserver-ad](https://github.com/kafeiou/docker-mailserver-ad)
- **Công cụ tạo cấu hình trực tuyến**: [https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html](https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html)
- **Kiến trúc hệ thống & Hướng dẫn kỹ thuật**: [ARCHITECTURE.vi.md](ARCHITECTURE.vi.md) | [Xem biểu đồ tương tác trực tuyến](https://kafeiou.github.io/docker-mailserver-ad/architecture.html)
- **Hướng dẫn Bảo mật Rspamd & Web UI**: [RSPAMD.vi.md](RSPAMD.vi.md) | [Hướng dẫn trực tuyến](https://kafeiou.github.io/docker-mailserver-ad/rspamd.html)
- **Bản Độc Lập Không Cần AD (Tích hợp LLDAP Web UI)**: [standalone-ldap/README.vi.md](standalone-ldap/README.vi.md)

---

## 🚀 Tính năng nổi bật
- **Tài khoản đăng nhập độc lập với Email**: Tên đăng nhập phải là tên tài khoản/mã nhân viên thuần túy (`sAMAccountName` / `uid`, ví dụ: tài khoản: `520001`, email: `william@smile.taipei`). Nghiêm cấm đăng nhập bằng địa chỉ email hoặc tên miền `@domain`.
- **Xác thực Active Directory / OpenLDAP**: Mặc định cổng 389, hỗ trợ tùy chọn `ENABLE_LDAPS=true` để mã hóa TLS qua cổng LDAPS 636. Tương thích Windows Server 2008R2~2025, NethServer 8+, Synology AD, và OpenLDAP. Nếu không có máy chủ Microsoft Active Directory, khuyến nghị cài đặt **[NethServer 8 trở lên](https://www.nethserver.org/)** để thay thế (hoặc dùng [standalone-ldap/](standalone-ldap/README.vi.md)).
- **Postfix Mail Transfer Agent (MTA)**.
- **Máy chủ Dovecot IMAP / POP3 / LMTP**.
- **Tự động trả lời email thông minh (Auto-Reply / Vacation)**: Hỗ trợ thiết lập báo nghỉ phép và phản hồi tự động bằng lệnh email truyền thống hoặc ngôn ngữ tự nhiên qua Ollama AI cục bộ (4 ngôn ngữ: Tiếng Việt, Tiếng Anh, Tiếng Trung phồn thể/giản thể) mà không cần giao diện Webmail.
- **OpenDKIM**: Ký và xác thực chữ ký số email.
- **Rspamd**: Bộ lọc thư rác hiệu suất cao với giao diện Web UI.
- **ClamAV**: Tích hợp quét mã độc/virus.
- **Hạn ngạch hòm thư (Quota)**: Mặc định 50GB (hệ thống luôn bật, tự động gửi cảnh báo khi dung lượng vượt quá 95%, có thể tùy chỉnh linh hoạt).
- **Email chào mừng bản địa hóa khi đăng nhập lần đầu (First-Login Localized Welcome Email)**: Khi nhân viên mới đăng nhập lần đầu qua ứng dụng email (Outlook, Thunderbird, iOS, Android), hệ thống tự động đọc thuộc tính `preferredLanguage` trong Active Directory (hỗ trợ Tiếng Việt, Tiếng Trung phồn thể/giản thể, Tiếng Anh, Tiếng Pháp, Tiếng Đức, Tiếng Nhật, Tiếng Tây Ban Nha, dự phòng Tiếng Anh) để gửi thông số máy chủ, hạn ngạch dung lượng động và hướng dẫn cấu hình chi tiết vào Hộp thư đến (INBOX).

---

## 🔌 Giao thức & Cổng kết nối (Ports)

| Giao thức | Cổng (Port) | Mã hóa |
| :--- | :--- | :--- |
| **SMTP** | `25` | Văn bản thuần / STARTTLS |
| **SMTPS** | `465` | SSL/TLS |
| **Submission** | `587` | STARTTLS |
| **POP3** | `110` | Văn bản thuần / STARTTLS |
| **POP3S** | `995` | SSL/TLS |
| **IMAP** | `143` | Văn bản thuần / STARTTLS |
| **IMAPS** | `993` | SSL/TLS |
| **ManageSieve** | `4190` | TLS |
| **Rspamd Web UI** | `11334` | HTTP (Khuyến nghị dùng Reverse Proxy) |

---

## ⚙️ Bắt đầu nhanh

### Cách 1: Sử dụng công cụ tạo trực tuyến (Khuyến nghị)
Truy cập [Công cụ tạo cấu hình trực tuyến (Online Generator)](https://kafeiou.github.io/docker-mailserver-ad/genLaunchCommand.html) để tạo tệp `docker-compose.yaml` hoặc lệnh `docker run` nhanh chóng chỉ với một cú nhấp chuột.

---

### Cách 2: Sử dụng Docker Compose (`docker-compose.yaml`)

1. Tạo tệp `docker-compose.yaml`:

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
      # - OLLAMA_HOST=http://192.168.1.100:11434  # Máy chủ GPU Ollama LAN (hỗ trợ xin nghỉ phép bằng văn nói)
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

2. Khởi chạy dịch vụ:
```bash
docker compose up -d
```

---

## 👤 Tài Khoản Nội Bộ Tích Hợp Sẵn (`postmaster` / `spam`) & Lệnh `localuser`

Container sẽ **tự động tạo sẵn hai hòm thư hệ thống nội bộ** ngay lần khởi chạy đầu tiên (hoàn toàn độc lập với AD/LDAP — **không cần tạo tài khoản `spam` trên AD/LDAP nữa**):
- **`postmaster@test.com`**: Hòm thư quản trị hệ thống (`abuse@` và `mailer-daemon@` tự động chuyển về đây, đồng thời nhận bản nén `.bz2` của `maillog` & `secure` tháng trước vào ngày mùng 2 hàng tháng).
- **`spam@test.com`**: Hòm thư cách ly thư rác Rspamd chuyên dụng.

### Lấy Mật Khẩu Ngẫu Nhiên Ban Đầu
Mật khẩu ngẫu nhiên 16 ký tự chỉ được tạo **một lần duy nhất** và in ra Docker logs (không lưu mật khẩu dạng chữ thuần trên ổ đĩa):
```bash
docker logs mailserver | grep -A 8 "INITIAL BUILT-IN LOCAL ACCOUNTS"
```

### Quản Lý Tài Khoản Nội Bộ (`localuser`)
Tên đăng nhập được **tách biệt hoàn toàn** với địa chỉ Email (tương tự `sAMAccountName` và `mail` trên AD, ví dụ đăng nhập `postmaster` cho `postmaster@test.com`, `spam` cho `spam@test.com`):
```bash
# Đổi mật khẩu theo tên đăng nhập (dùng lệnh này để đặt lại nếu quên hoặc đã xóa logs)
docker exec -it mailserver localuser passwd postmaster
docker exec -it mailserver localuser passwd spam

# Thêm tài khoản nội bộ bổ sung với tên đăng nhập và Email độc lập
docker exec -it mailserver localuser add sysadmin billing@test.com

# Liệt kê hoặc xóa tài khoản nội bộ (postmaster / spam tích hợp sẵn được bảo vệ không thể xóa)
docker exec -it mailserver localuser list
docker exec -it mailserver localuser del sysadmin
```
> 💡 **Chế độ thuần nội bộ (Không cần LDAP)**: Để trống biến môi trường `HOST_IP` để tự động tắt truy vấn LDAP trên Postfix/Dovecot và vận hành hoàn toàn bằng tài khoản nội bộ `localuser`.

---

## 🌐 Quản Lý Đa Tên Miền (Lệnh `maildomain`)

Khi cần vận hành nhiều tên miền email trên cùng một máy chủ, tất cả tên miền dùng chung `HOST_NAME` và một chứng chỉ TLS duy nhất (không cần cấu hình SNI), trong khi mỗi tên miền phụ có riêng **khóa OpenDKIM / Rspamd 2048-bit**, **`postmaster_<domain>`** (`postmaster@` + `abuse@`) và **`spam_<domain>`** (hòm thư cách ly riêng theo tên miền):

```bash
# Liệt kê tất cả tên miền đang quản lý (tự động nhận diện tên miền PRIMARY cũ)
docker exec -it mailserver maildomain list

# Thêm tên miền phụ (tự cấu hình Postfix/OpenDKIM/Rspamd, tạo postmaster/spam và in bản ghi DNS)
docker exec -it mailserver maildomain add test2.com

# Xem bản ghi DNS đầy đủ (MX, SPF, DKIM TXT, DMARC) của tên miền chính (không cần tham số) hoặc tên miền phụ
docker exec -it mailserver maildomain dkim
docker exec -it mailserver maildomain dkim test2.com

# Kiểm tra cấu hình nội bộ và truy vấn DNS thực tế
docker exec -it mailserver maildomain check

# Xóa tên miền phụ (giữ nguyên tệp thư trong /home/vmail; tên miền PRIMARY được bảo vệ)
docker exec -it mailserver maildomain del test2.com
```

---

## 🛠️ Tự Build Image tại máy cục bộ
```bash
git clone https://github.com/kafeiou/docker-mailserver-ad.git
cd docker-mailserver-ad
docker build -t kafeiou/docker-mailserver-ad:latest --no-cache .
```
