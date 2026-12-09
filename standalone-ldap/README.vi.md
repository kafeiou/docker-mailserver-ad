# 🚀 Hướng Dẫn Triển Khai Độc Lập: MailServer + LLDAP (Không Cần Active Directory)

🌐 **Language / 語言 / Ngôn ngữ**:  
[English](README.md) | [繁體中文](README.zh-TW.md) | [简体中文](README.zh-CN.md) | [Tiếng Việt](README.vi.md)

> 🔙 Quay lại tài liệu chính: [../README.vi.md](../README.vi.md)

---

## 📌 Phù Hợp Cho Ai?
Nếu bạn **không có máy chủ Microsoft Active Directory (AD) / Domain Controller** nhưng vẫn muốn triển khai nhanh một máy chủ email doanh nghiệp hoàn chỉnh (**Postfix + Dovecot + Rspamd + ClamAV + Thu hồi email + Quản lý hạn ngạch**), hãy sử dụng trực tiếp thư mục này.

Giải pháp này tích hợp sẵn **[LLDAP](https://github.com/lldap/lldap)** siêu nhẹ (~20MB RAM, tích hợp SQLite và giao diện Web quản trị hiện đại), tự động đồng bộ tham số cho cả `lldap` và `mailserver` thông qua một tệp `.env` duy nhất.

---

## ⚡ Các Bước Khởi Chạy Nhanh

### 1. Tạo và Chỉnh Sửa `.env`
```bash
cd standalone-ldap
cp .env.example .env
vi .env
```

Chỉ cần cập nhật các biến chính trong `.env` (tự động áp dụng cho cả `lldap` và `mailserver`, **không cần sửa `docker-compose.yml`**):

| Biến môi trường | Mô tả | Ví dụ |
| :--- | :--- | :--- |
| `DOMAIN_NAME` / `HOST_NAME` | Tên miền email và hostname | `example.com` / `mail.example.com` |
| `LDAP_BASE_DN` | Base DN tương ứng với tên miền | `dc=example,dc=com` |
| `LDAP_ADMIN_PASSWORD` | Mật khẩu quản trị LLDAP Web UI & LDAP bind | `YourStrongPass123!` |
| `SPAM_EMAIL` | Hộp thư cách ly thư rác | `spam@example.com` |
| `LLDAP_JWT_SECRET` / `LLDAP_KEY_SEED` | Chuỗi bí mật ngẫu nhiên ≥32 ký tự (không đổi sau khi tạo) | *(chuỗi ngẫu nhiên)* |

### 2. Khởi Chạy Dịch Vụ
```bash
docker compose up -d
```

### 3. Mở Giao Diện Web Tạo Tài Khoản Email
1. Mở trình duyệt truy cập: `http://<IP_MÁY_CHỦ>:17170`
2. Đăng nhập bằng tài khoản quản trị:
   - **Username**: `admin` (hoặc `LDAP_ADMIN_USER` bạn đã đặt)
   - **Password**: Mật khẩu `LDAP_ADMIN_PASSWORD` bạn đã đặt
3. Chọn **"Users"** ➔ **"Create a user"** để tạo tài khoản mới:
   - **User ID (`uid`)**: Tên đăng nhập viết thường thuần túy (ví dụ `john`, không kèm `@domain`; dùng để đăng nhập IMAP/POP3/SMTP).
   - **Email (`mail`)**: Địa chỉ email đầy đủ (ví dụ `john@example.com`).
   - **Password**: Mật khẩu hộp thư của người dùng.
4. **Tạo tài khoản cách ly thư rác**: Nhớ tạo thêm tài khoản khớp với `SPAM_EMAIL` (ví dụ `User ID = spam`, `Email = spam@example.com`) để Rspamd lưu thư cách ly.

---

## 🛠️ Thuộc Tính Tùy Chọn Nâng Cao (LLDAP User Schema)
Trong mục **"User Schema"** của LLDAP Web UI, bạn có thể thêm các thuộc tính chuỗi tùy chỉnh để bật tính năng nâng cao:

- **Thư chào mừng theo ngôn ngữ**: Thêm `preferredLanguage` (`vi`, `en`, `zh-TW`, `zh-CN`, `ja`, v.v.).
- **Giới hạn chỉ gửi/nhận nội bộ**: Thêm `description` và điền giá trị `local_only` cho tài khoản bị giới hạn.

---

## 🔒 Lưu Ý Bảo Mật
- **Cô lập cổng LDAP 389**: `docker-compose.yml` chỉ gắn LDAP vào `127.0.0.1:389:3890` nên cổng 389 không bao giờ bị lộ ra Internet, chỉ `mailserver` trên cùng máy chủ kết nối qua `HOST_IP=127.0.0.1`.
- **Bảo vệ Web UI (Cổng 17170)**: Trên môi trường thực tế, nên giới hạn cổng `17170` chỉ truy cập qua mạng nội bộ/VPN hoặc đặt sau Reverse Proxy HTTPS (Nginx / Caddy).

---

## 🔐 Tùy Chọn: Phiên Bản LDAPS (Cổng 636 TLS)
Để kiểm thử hoặc chạy **LDAPS (Cổng 636)** với `ENABLE_LDAPS=true` (mở sẵn `636:6360` cho mạng LAN kiểm thử):
```bash
docker compose -f docker-compose.ldaps.yml up -d
```
- Dùng chung `/etc/letsencrypt/live/${HOST_NAME}/` giữa LLDAP và MailServer: tự động tạo chứng chỉ tự ký SHA-256 nếu chưa có, và tự động dùng chứng chỉ Let's Encrypt chính thức khi bạn cấp sau này.
- Sử dụng các volume `mailserver_ldaps_*` tách biệt, không xung đột với bản cổng 389.
