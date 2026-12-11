# 🛡️ Hướng Dẫn Bảo Mật Email & Quản Trị Rspamd Web UI

Dự án tích hợp sâu **Công cụ lọc thư rác hiệu năng cao Rspamd**, **Quét mã độc ClamAV**, **Danh sách trắng/đen đa chiều**, **Giải nén kiểm tra tệp đính kèm chuyên sâu**, và kiến trúc **Cách ly không trả thư (Zero-Bounce Quarantine `SPAM_EMAIL`)** nhằm cung cấp giải pháp bảo mật toàn diện cho máy chủ thư điện tử doanh nghiệp.

---

## 🏛️ 1. Kiến Trúc Lọc & Quy Trình Xử Lý Thư

```mermaid
graph TD
    Sender["Người gửi bên ngoài / Ứng dụng"] -->|"SMTP :25/:465/:587"| Postfix["Postfix MTA"]
    Postfix -->|"Phân tích luồng Milter"| Rspamd["Rspamd Core Engine (:11334)"]
    
    subgraph Analysis ["Kiểm Tra Đa Tầng"]
        Rspamd -->|"Kiểm tra giao thức & Nguồn gốc"| Proto["SPF / DKIM / DMARC / MX Check / Phishing"]
        Rspamd -->|"Khớp quy tắc & Danh sách"| Maps["Danh sách Trắng/Đen / Từ khóa / Tệp đính kèm"]
        Rspamd -->|"Quét virus (:3310 socket)"| ClamAV["ClamAV Quét mã độc & Virus"]
        Rspamd -->|"Học máy thống kê"| Bayes["Mạng nơ-ron Bayes Valkey/Redis"]
    end
    
    Analysis --> Score{"Đánh Giá Điểm & Hành Động"}
    
    Score -->|Điểm < 8| Clean["[Thư Hợp Lệ] Cho phép ➔ Giao vào Maildir Hộp thư đến"]
    Score -->|Điểm 8 ~ 14.9| TagSubject["[Thư Nghi Ngờ] rewrite_subject gắn thẻ tiêu đề ➔ Hộp thư đến"]
    Score -->|add_header mặc định 15 ~ 29.9| UserJunk["[Thư Rác Vừa] Sieve Giao 2 Bản ➔ Junk Người Dùng (tự xóa 30 ngày) + Bản sao SPAM_EMAIL"]
    Score -->|reject mặc định ≧ 30| Quarantine["[Thư Rác Điểm Cao] Chuyển Hướng Zero-Bounce ➔ Chỉ vào SPAM_EMAIL (Không vào hộp thư người dùng)"]
```

> 💡 Tất cả ngưỡng điểm trên đều có thể điều chỉnh trực tiếp bất cứ lúc nào trên Rspamd Web UI tại **Configuration ➔ Actions** (có hiệu lực ngay, không cần sửa mã hay khởi động lại container).

---

## 🌐 2. Giao Diện Quản Trị Web (Web UI)

Rspamd tích hợp sẵn giao diện Web hiện đại, cung cấp số liệu phân tích thời gian thực, điều chỉnh quy tắc lọc trực tuyến, quản lý danh sách trắng/đen và công cụ quét học máy.

### 🔑 Thông Tin Đăng Nhập & Địa Chỉ Truy Cập
- **Địa chỉ Web UI**: `http://<IP_MÁY_CHỦ>:11334`
  > 💡 **Ghi chú**: Nếu máy chủ có cấu hình Reverse Proxy (như Nginx, Proxmox Mail Gateway hoặc chứng chỉ SSL Apache), bạn cũng có thể truy cập an toàn qua `https://<TÊN_MIỀN>:11334` hoặc đường dẫn phụ.
- **Mật khẩu quản trị mặc định**: **`kafeiou.pw`**

---

### 🔒 Hướng Dẫn Đổi Mật Khẩu Web UI

Để thay đổi mật khẩu quản trị mặc định, hãy thực hiện các bước sau trên máy chủ:

#### Bước 1: Tạo mã băm mật khẩu mới (Hash)
```bash
docker exec -it mailserver rspamadm pw --encrypt -p 'MatKhauMoiCuaBan'
```
*Kết quả ví dụ: `$2$tmssocwxeoue5888d64preqqkn5sx733$om8jyy4agf9qff5rdcmkk4t6hk4nzhrnyd51eo14fqqtmaq1suey`*

#### Bước 2: Cập nhật tệp cấu hình
Chỉnh sửa tệp `local.d/worker-controller.inc` trong thư mục volume `mailserver_rspamd_conf` trên máy chủ:
```ini
password = "$2$chuoi_hash_vua_tao";
bind_socket = "0.0.0.0:11334";
```

#### Bước 3: Nạp lại cấu hình ngay lập tức (Không cần khởi động lại container)
```bash
docker exec -it mailserver rspamadm control reload
```

---

## 📦 3. Cơ Chế Cách Ly Không Trả Thư (Zero-Bounce) & Khôi Phục `SPAM_EMAIL`

Các máy chủ email truyền thống khi phát hiện thư rác thường trả về `5xx Reject`, điều này gây ra hai rủi ro lớn:
1. **Dò quét tài khoản**: Kẻ gửi thư rác có thể dựa vào phản hồi lỗi để xác định tài khoản nội bộ có tồn tại hay không.
2. **Mất thư kinh doanh quan trọng**: Nếu thư của khách hàng bị cấu hình sai SPF nhẹ dẫn đến nhận diện nhầm, thư sẽ bị từ chối vĩnh viễn và không thể lấy lại.

### 🛡️ Cơ Chế Bảo Vệ Tích Hợp:
1. **Chính sách không trả thư (Zero-Bounce)**: Trong [`actions.conf`](rspamd/local.d/actions.conf), `reject` được đặt thành `null`. Thư rác điểm cao (≧ 15 điểm) sẽ thực thi `add_header` (gắn thẻ `X-Spam: YES` và `X-Rspamd-Action: add header`).
2. **Tự động chuyển hướng cách ly**: Postfix bắt các tiêu đề này thông qua [`milter_header_checks`](postfix_config/milter_header_checks) và tự động thực hiện lệnh `REDIRECT` về hòm thư chỉ định **`SPAM_EMAIL`** (ví dụ: `spam@kafeiou.pw`, mặc định là `postmaster`).

---

### 🎣 Cách Quản Trị Viên Khôi Phục Thư Nhận Diện Nhầm

Khi người dùng phản hồi không nhận được thư của đối tác, quản trị viên có thể dễ dàng khôi phục:

1. **Mở ứng dụng Email**: Đăng nhập vào hòm thư **`SPAM_EMAIL`** (ví dụ: `spam@kafeiou.pw`) bằng Thunderbird, Outlook hoặc Webmail.
2. **Tìm kiếm và nhận diện**:
   - Tiêu đề thư cách ly có ghi chú rõ ràng:
     - `X-Spam: YES`
     - `X-Rspamd-Action: add header`
     - `X-Quarantine-Reason: High spam score`
3. **Khôi phục chỉ với 1 thao tác**: Nhấn **"Chuyển tiếp (Forward)"** hoặc **"Gửi lại (Resend)"** thư đó đến đúng người nhận nội bộ. Không làm gián đoạn công việc!

---

## 📑 4. Quản Lý Danh Sách Trắng / Đen (Trực Tuyến Qua Web UI)

Dự án đã quy tụ toàn bộ các cấu hình tùy biến (danh sách đen/trắng, quy tắc biểu thức chính quy, đuôi tệp nguy hiểm và cách ly chuyển tiếp) vào thư mục `/etc/rspamd/kafeiou.d/` và được nạp tự động thông qua `.include` và `rspamd.local.lua`:
- **`kafeiou_multimap.conf`**: Định nghĩa danh sách trắng/đen nội bộ, lọc tiêu đề và tệp đính kèm nguy hiểm, được tự động nạp bởi `local.d/multimap.conf`.
- **`kafeiou_groups.conf`**: Đăng ký nhóm Symbol, điểm mặc định và mô tả (kèm tên tệp danh sách) cho toàn bộ quy tắc tùy biến, được tự động nạp bởi `local.d/groups.conf` giúp quản trị viên tìm kiếm và chỉnh điểm trực tiếp trong thẻ **Symbols** trên Web UI.
- **`kafeiou_spf.conf`**: Định nghĩa danh sách IP ngoại lệ SPF, được tự động nạp bởi `local.d/spf.conf`.
- **`kafeiou_regexp.conf`**: Định nghĩa quy tắc Regex tùy biến, được tự động nạp bởi `local.d/regexp.conf`.
- **`quarantine_redirect.lua`**: Bộ lọc cách ly sau xử lý, được nạp an toàn khi khởi động qua `/etc/rspamd/rspamd.local.lua`.
- **Dọn dẹp tệp thừa**: Các tệp không còn sử dụng hoặc trùng lặp với mặc định (`ratelimit.conf`, `greylist-whitelist-domains.inc`, `mx_check.conf`, `phishing.conf`) trong `local.d/` đã được loại bỏ hoàn toàn.

Quản trị viên không cần truy cập máy chủ sửa tệp cấu hình thủ công. Bạn có thể quản lý trực quan trên **Rspamd Web UI**:

1. Đăng nhập `http://<IP_MÁY_CHỦ>:11334`.
2. Chuyển đến mục **"Configuration" ➔ "Maps"** trên thanh điều hướng.
3. Nhấp vào danh sách tương ứng để thêm, sửa hoặc xóa. **Cấu hình có hiệu lực ngay sau khi lưu**!

---

### 🎚️ Danh Sách Tùy Biến & Điều Chỉnh Điểm Trực Tuyến (Thẻ `Symbols`)

Toàn bộ quy tắc danh sách tùy biến đã được đăng ký qua `kafeiou_groups.conf` trong nhóm **`kafeiou_custom`** (cùng 5 quy tắc AHBL từ `local.d/multimap.conf` trong nhóm **`ahbl_custom`**).

**Cách tìm kiếm và chỉnh điểm trên Web UI:**
1. Chọn thẻ **"Symbols"** trên thanh điều hướng.
2. Nhập **`kafeiou_custom`**, **`ahbl_custom`**, bất kỳ **tên Symbol** nào, hoặc **tên tệp danh sách** (ví dụ: `blacklist.inc`, `bad_extensions.map`) vào ô tìm kiếm.
3. Chỉnh điểm ở cột bên phải rồi nhấn **Save**—thay đổi sẽ được lưu tự động vào `/var/lib/rspamd/rspamd_dynamic` và **có hiệu lực ngay lập tức** (không cần khởi động lại container).

#### Bảng Đối Chiếu Danh Sách `kafeiou_custom` (`/etc/rspamd/kafeiou.d/`)

| Phân loại | Tên Symbol | Tệp Danh Sách | Điểm Mặc Định | Mô tả |
| :--- | :--- | :--- | :---: | :--- |
| **Danh sách trắng** | `LOCAL_WL_DOMAIN` | `local_wl_domain.inc` | `-10.0` | Tên miền người gửi tin cậy |
| **Danh sách trắng** | `LOCAL_WL_FROM` | `local_wl_from.inc` | `-10.0` | Địa chỉ Email người gửi tin cậy |
| **Danh sách trắng** | `LOCAL_WL_IP` | `local_wl_ip.inc` | `-10.0` | IP / CIDR nguồn tin cậy |
| **Danh sách đen** | `CUSTOM_BLOCK_HEADER` | `blacklist.inc` | `40.0` | Chặn tên miền trong tiêu đề From (hỗ trợ Regex) |
| **Danh sách đen** | `LOCAL_BL_FROM` | `local_bl_from.map.inc` | `15.0` | Email người gửi bị chặn (hỗ trợ Regex) |
| **Danh sách đen** | `LOCAL_BL_IP` | `local_bl_ip.map.inc` | `15.0` | IP / CIDR nguồn bị chặn (chỉ IP/CIDR thuần, không hỗ trợ Regex) |
| **Danh sách đen** | `LOCAL_BL_RCPT` | `local_bl_rcpt.map.inc` | `15.0` | Email người nhận bị chặn (hỗ trợ Regex) |
| **Lọc tiêu đề** | `W_SPAM_SUBJECT` | `w_spam_subject.inc` | `2.0` | Danh sách từ khóa tiêu đề spam 1 (hỗ trợ Regex) |
| **Lọc tiêu đề** | `W_SPAM_SUBJECT_2` | `w_spam_subject_2.inc` | `2.0` | Danh sách từ khóa tiêu đề spam 2 (hỗ trợ Regex) |
| **Lọc tiêu đề** | `W_SPAM_SUBJECT_DENY` | `w_spam_subject_deny.inc` | `100.0` | Danh sách chặn tuyệt đối theo tiêu đề (hỗ trợ Regex) |
| **Lọc nội dung** | `W_CONTENT_SPAM_TEXT` | `content_keywords.map` | `10.0` | Từ khóa rác trong nội dung thư (hỗ trợ Regex) |
| **Tệp nguy hiểm** | `BAD_ATTACHMENT` | `bad_extensions.map` | `15.0` | Phát hiện phần mở rộng tệp đính kèm nguy hiểm |
| **Tệp nguy hiểm** | `BAD_ARCHIVE_ATTACHMENT` | `bad_extensions.map` | `15.0` | Phát hiện tệp nguy hiểm bên trong tệp nén |

> 💡 **Ghi chú (nhóm `ahbl_custom`)**: 5 quy tắc AHBL tích hợp trong `local.d/multimap.conf` (`AHBL_SPAMSIGNS_BODY`, `AHBL_SPAMSIGNS_CS`, `AHBL_BADREP_DOMAINS_URL`, `AHBL_SPAMSIGNS_SUBJECT`, `AHBL_SPAMEMAIL_FROM` tại `/etc/rspamd/local.d/ahbl/`) cũng đã được đăng ký và có thể tìm theo `ahbl_custom` trong thẻ **Symbols**.

---

### 📋 Các Danh Sách Phổ Biến & Ví Dụ Thực Tế:

#### ① Danh sách trắng tên miền (`LOCAL_WL_DOMAIN`)
- **Đường dẫn**: `$CONFDIR/kafeiou.d/local_wl_domain.inc`
- **Tác dụng**: Cho phép toàn bộ email từ các tên miền tin cậy đi qua mà không bị tính điểm thư rác.
- **Ví dụ**:
  ```text
  google.com
  microsoft.com
  smile.taipei
  important-partner.com.tw
  ```

#### ② Danh sách trắng địa chỉ Email (`LOCAL_WL_FROM`)
- **Đường dẫn**: `$CONFDIR/kafeiou.d/local_wl_from.inc`
- **Ví dụ**:
  ```text
  boss@partner-company.com
  vip-service@bank.com.tw
  ```

#### ③ Danh sách trắng IP / Dải mạng (`LOCAL_WL_IP`)
- **Đường dẫn**: `$CONFDIR/kafeiou.d/local_wl_ip.inc`
- **Ví dụ**:
  ```text
  10.192.130.0/24
  192.168.1.100
  203.0.113.50
  ```

#### ④ Danh sách đen tên miền (`CUSTOM_BLOCK_HEADER`)
- **Đường dẫn**: `$CONFDIR/kafeiou.d/blacklist.inc`
- **Tác dụng**: Cộng ngay **+40.0 điểm**, tự động kích hoạt chuyển tiếp vào hòm thư cách ly.
- **Ví dụ**:
  ```text
  phishing-scam.xyz
  spammer-network.top
  ```

#### ⑤ Danh sách đen người gửi (`LOCAL_BL_FROM`)
- **Đường dẫn**: `$CONFDIR/kafeiou.d/local_bl_from.map.inc`
- **Ví dụ**:
  ```text
  service@fake-bank-alert.com
  lottery-winner@promo.net
  ```

#### ⑥ Chặn tuyệt đối theo tiêu đề (`W_SPAM_SUBJECT_DENY`)
- **Đường dẫn**: `$CONFDIR/kafeiou.d/w_spam_subject_deny.inc`
- **Tác dụng**: Hỗ trợ biểu thức chính quy (Regex), cộng ngay **+100.0 điểm** để cách ly tuyệt đối!
- **Ví dụ**:
  ```text
  /online casino/i
  /lottery winner.*claim now/i
  /Bitcoin.*Transfer.*Claim/i
  /urgent.*wire transfer.*verification/i
  ```

#### ⑦ Lọc từ khóa nội dung thư (`W_CONTENT_SPAM_TEXT`)
- **Đường dẫn**: `/etc/rspamd/kafeiou.d/content_keywords.map`
- **Ví dụ**:
  ```text
  /daily high income guaranteed/i
  /claim government subsidy/i
  /Your account has been suspended.*click here/i
  ```

#### ⑧ Chặn tệp đính kèm nguy hiểm (`BAD_ATTACHMENT` / `BAD_ARCHIVE_ATTACHMENT`)
- **Đường dẫn**: `$CONFDIR/kafeiou.d/bad_extensions.map`
- **Tác dụng**: Chặn các tệp thực thi độc hại đính kèm trực tiếp hoặc **nằm sâu trong tệp nén ZIP/RAR** (+15.0 điểm).
- **Danh sách đuôi tệp mặc định**:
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

## 🧠 5. Quét Virus ClamAV & Học Máy Bayes (Bayesian Learning)

### 🦠 Tích hợp diệt virus ClamAV
- Rspamd tự động chuyển toàn bộ tệp đính kèm qua Socket `/var/run/clamd.scan/clamd.sock` để ClamAV quét mã độc và virus.
- Thư có virus sẽ bị đánh dấu và cách ly tự động theo chính sách.

### 📚 Huấn Luyện Bộ Phân Loại Bayes & Tự Động Học
Rspamd sử dụng học máy thống kê để ghi nhớ đặc trưng từ vựng của thư sạch (Ham) và thư rác (Spam):

> 💡 **Ngưỡng kích hoạt**: Mặc định Bayes cần học đủ ít nhất **200 thư Ham + 200 thư Spam** (`min_learns = 200`) mới bắt đầu tính điểm (`BAYES_SPAM` / `BAYES_HAM`). Kiểm tra số lượng đã học bằng: `docker exec -it mailserver rspamc stat | grep -iE "learned|bayes"`.

#### Cách A: Qua Giao Diện Web UI ("Scan / Learn")
1. Vào tab **"Scan / Learn"** trên Web UI và dán **toàn bộ mã nguồn email (bao gồm Header)**.
2. Chọn nút tương ứng:
   - **Scan message**: Chỉ quét thử điểm và quy tắc khớp (**không học**, dùng để kiểm tra nguyên nhân nhận nhầm).
   - **Upload Ham (Learn Ham)**: Dạy hệ thống đây là thư sạch khi có thư hợp lệ bị chặn nhầm.
   - **Upload Spam (Learn Spam)**: Dạy hệ thống đây là thư rác khi có thư rác lọt vào hộp thư đến.

#### Cách B: Huấn Luyện Hàng Loạt Cả Thư Mục Qua CLI (Nhanh Đạt Mốc 200 Thư)
```bash
# Huấn luyện hàng loạt thư sạch (Ham) từ hộp thư đến của một người dùng sạch
docker exec -it mailserver rspamc learn_ham /home/vmail/<user@domain>/Maildir/cur/

# Huấn luyện hàng loạt thư rác (Spam) từ hộp thư cách ly đã kiểm chứng
docker exec -it mailserver rspamc learn_spam /home/vmail/<SPAM_EMAIL>/Maildir/cur/
```

#### Cách C: Bật Tự Động Học Hoàn Toàn (`autolearn = true`)
- **Tác dụng**: Khi bật, Rspamd sẽ tự động dùng **thư sạch điểm thấp rõ rệt** để học thành Ham và **thư rác điểm cao** để học thành Spam mà không cần quản trị viên nạp thủ công từng thư, giúp bộ lọc ngày càng chính xác.
- **Cách bật**: Tạo hoặc chỉnh sửa `/etc/rspamd/local.d/classifier-bayes.conf`:
  ```hcl
  autolearn = true;
  ```
  Sau đó khởi động lại container (`docker restart mailserver`) để áp dụng (dữ liệu học được lưu bền vững trong Valkey / `mailserver_rspamd_var`).

---

## ♻️ 6. Cơ Chế Chống Trùng Lặp Email Đến (Message-ID Deduplication)

Dự án tích hợp sẵn **Bộ lọc chống trùng lặp email đến** (`/etc/rspamd/kafeiou.d/dedup.lua`) dựa trên Rspamd Prefilter (`DEDUP_MESSAGE_ID`) và Valkey nội bộ (cổng `6379`), giúp ngăn chặn tình trạng hộp thư nhận nhiều bản sao do máy chủ gửi bên ngoài thử lại hoặc MX dự phòng gửi lặp.

### ⚙️ Cơ Chế Hoạt Động & Phòng Ngừa Sai Sót
- **Khóa lưu trữ & Thời hạn (TTL)**: Lưu khóa `dedup:<email_người_nhận_chữ_thường>:<Message-ID>` vào Valkey (`SET ... NX EX 86400`), mặc định chặn thư trùng trong **24 giờ (86400 giây)**.
- **Hủy im lặng (Zero-Bounce)**: Khi phát hiện thư trùng, Rspamd trả về hành động Milter `discard` để loại bỏ im lặng mà không gửi thư báo lỗi (bounce), đồng thời bỏ qua các bước quét sau để tiết kiệm tài nguyên.
- **Các quy tắc loại trừ an toàn**:
  - Bỏ qua **người dùng nội bộ đã xác thực** (`task:get_user()`) và **thư gửi cục bộ** (không có IP, `127.0.0.1`, `::1`) để không ảnh hưởng đến thông báo hệ thống hay tính năng thu hồi email, nhưng vẫn tương thích với Mail Gateway / NAT trong mạng LAN.
  - Bỏ qua email **không có tiêu đề `Message-ID`** (Rspamd trả về `'undef'`) để tránh xóa nhầm email cảnh báo thiết bị.
  - Chỉ áp dụng cho thư **một người nhận** (`#rcpts == 1`).
  - **Cơ chế Fail-Open**: Nếu Valkey tạm thời mất kết nối hoặc quá thời gian chờ, hệ thống tự động cho thư đi qua để đảm bảo không mất thư.

### 🔍 Cách Kiểm Tra & Gỡ Lỗi
Container sử dụng **Valkey** trên cổng mặc định **`6379`** (dùng `valkey-cli`, không dùng `redis-cli -p 7379`):

```bash
# 1. Xem danh sách các khóa đang chống trùng lặp (khuyên dùng --scan để không gây nghẽn Valkey)
docker exec -it mailserver valkey-cli --scan --pattern "dedup:*"

# (Hoặc dùng keys trong môi trường thử nghiệm ít thư)
docker exec -it mailserver valkey-cli keys "dedup:*"

# 2. Xem thời gian chặn còn lại (giây) của một bản ghi
docker exec -it mailserver valkey-cli TTL "dedup:<email_người_nhận>:<Message-ID>"

# 3. Xóa thủ công một khóa khi kiểm thử để cho phép nhận lại thư
docker exec -it mailserver valkey-cli DEL "dedup:<email_người_nhận>:<Message-ID>"

# 4. Kiểm tra nhật ký các thư trùng bị Rspamd loại bỏ
docker exec -it mailserver grep "Duplicate email discarded" /var/log/rspamd/rspamd.log
```

### 🔧 Cách Tắt Hoặc Tùy Chỉnh (Nếu Không Cần Dùng)

#### Cách A: Tắt trực tiếp bằng công tắc trong tệp Lua (Khuyên dùng)
1. Mở tệp `/etc/rspamd/kafeiou.d/dedup.lua` (nằm trong volume `/etc/rspamd`):
   ```lua
   local DEDUP_ENABLED = false  -- Đổi thành false để tắt hoàn toàn tính năng chống trùng lặp
   local DEDUP_TTL     = 86400  -- Hoặc tùy chỉnh thời gian chặn (giây, ví dụ 3600 = 1 giờ)
   ```
2. Khởi động lại container Docker để áp dụng thay đổi:
   ```bash
   docker restart mailserver
   ```

#### Cách B: Gỡ khỏi điểm nạp khởi động
1. Mở `/etc/rspamd/rspamd.local.lua` và chú thích (comment) dòng nạp tệp:
   ```lua
   -- pcall(dofile, "/etc/rspamd/kafeiou.d/dedup.lua")
   ```
2. Chạy `docker restart mailserver` để khởi động lại container và áp dụng thay đổi.

---

## ⚡ 7. Bảng Tra Cứu Lệnh Quản Trị Nhanh

| Mục đích | Lệnh thực thi |
| :--- | :--- |
| **Nạp lại cấu hình Rspamd (Không gián đoạn)** | `docker exec -it mailserver rspamadm control reload` |
| **Tạo mã băm mật khẩu mới** | `docker exec -it mailserver rspamadm pw --encrypt -p '<mat_khau_moi>'` |
| **Kiểm tra cú pháp cấu hình** | `docker exec -it mailserver rspamadm configtest` |
| **Xem trực tiếp nhật ký quét Rspamd** | `docker exec -it mailserver tail -f /var/log/rspamd/rspamd.log` |
| **Xem bộ đếm thống kê** | `docker exec -it mailserver rspamc stat` |
| **Quét kiểm tra thử 1 tệp EML** | `docker exec -it mailserver rspamc symbols < /path/to/mail.eml` |
| **Xem bộ nhớ đệm chống trùng lặp Valkey** | `docker exec -it mailserver valkey-cli --scan --pattern "dedup:*"` |
| **Làm mới bộ nhớ đệm SBOM hệ thống** | `docker exec -it mailserver python3 /usr/lib/dovecot/sieve-pipe/generate_sbom.py` |
| **Quản lý DKIM & Cách ly đa tên miền** | `docker exec -it mailserver maildomain list` / `maildomain add <domain>` (tự động cách ly thư rác theo từng `spam@<domain>`) |

---

## 📦 8. Tiện Ích SBOM (Danh Mục Thành Phần Phần Mềm) & Kiểm Tra Cập Nhật Bảo Mật

Dự án tích hợp sẵn **trình xem SBOM (Software Bill of Materials) có bảo vệ bằng mật khẩu** ngay trên Rspamd Web UI, giúp quản trị viên nhanh chóng kiểm kê phiên bản hệ điều hành, dịch vụ email cốt lõi và toàn bộ gói RPM để rà soát lỗ hổng CVE và cập nhật bảo mật.

### 🔍 Cách Sử Dụng
1. Đăng nhập Rspamd Web UI (`http://<IP_MÁY_CHỦ>:11334`) và nhấp **`SBOM`** trên thanh điều hướng (hoặc truy cập trực tiếp `http://<IP_MÁY_CHỦ>:11334/sbom.html`).
2. **Dùng chung xác thực Rspamd**: Trang tự động kế thừa mật khẩu phiên đăng nhập Rspamd Web UI (hoặc yêu cầu nhập mật khẩu Rspamd Controller nếu mở trực tiếp). Dữ liệu được đọc qua API `/maps` và `/getmap` có bảo vệ mật khẩu từ `/var/lib/rspamd/sbom-cache.json`—**không bao giờ công khai danh sách gói dưới dạng tệp tĩnh không xác thực**.
3. **Tìm kiếm & Xuất báo cáo**:
   - Gõ từ khóa (ví dụ `openssl`, `postfix`, `dovecot`, `rspamd`) vào ô tìm kiếm để lọc tức thì; các mục khớp sẽ tự động mở rộng.
   - Nhấn **`Export CycloneDX 1.5 (JSON)`** để xuất chuẩn CycloneDX 1.5 kèm PURL `pkg:rpm/rocky/...`, sẵn sàng đưa vào **Trivy / Grype / Dependency-Track** quét lỗ hổng CVE.
   - Nhấn **`Export CSV`** để xuất bảng tính phục vụ kiểm toán.

### 🛡️ Đảm Bảo Tương Thích Khi Nâng Cấp Rspamd
Tiện ích SBOM được thiết kế tách biệt hoàn toàn nên **không bị ảnh hưởng khi nâng cấp Rspamd**:
- **Giao diện độc lập**: `/usr/share/rspamd/www/sbom.html` hoạt động độc lập, không chỉnh sửa hay phụ thuộc vào JS lõi của Rspamd.
- **API chính thức ổn định**: `/etc/rspamd/kafeiou.d/sbom_map.lua` chỉ sử dụng API chính thức `rspamd_config:add_map` + `/getmap` và được nạp qua `pcall`, không bao giờ làm lỗi tiến trình Rspamd.
- **Tự khôi phục nút điều hướng**: Nếu bản nâng cấp RPM của Rspamd ghi đè `/usr/share/rspamd/www/index.html`, `setup.sh` sẽ tự động chèn lại liên kết `SBOM` khi khởi động container (và đường dẫn `/sbom.html` luôn truy cập trực tiếp được).
