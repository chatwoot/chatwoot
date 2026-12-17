# Quản lý khóa ký license (dành cho người vận hành)

Tài liệu này giả định bạn **không phải kỹ sư phần mềm** nhưng là người sẽ tự tay cấp license cho từng
partner sau này. Mọi lệnh dưới đây chạy trên **máy của bạn** (không phải máy partner), trong thư mục
gốc của repo `chatwoot`, với Ruby đã cài sẵn (máy build/CI, hoặc một máy dev có Ruby).

## 1. Hai loại khóa, đừng nhầm lẫn

| | Private key | Public key |
|---|---|---|
| Việc của nó | **Ký** license | **Kiểm tra** license |
| Ai giữ | Chỉ bạn (vendor) | Nằm trong mọi image on-prem |
| Bị lộ thì sao | **Nghiêm trọng**: ai có file này ký được license giả cho bất kỳ ai | Không sao — nó chỉ dùng để kiểm tra, không ký được gì |
| Tên file | `ed25519_private.pem` | `ed25519_public.pem` |

**Luật duy nhất cần nhớ: private key không bao giờ rời khỏi máy bạn, không commit vào git, không đưa
vào bất kỳ Docker image nào gửi cho partner.**

## 2. Tạo khóa lần đầu (chỉ làm một lần, cho toàn bộ sản phẩm)

```bash
cd chatwoot
ruby tools/license-issuer/license_tool.rb keygen --out ~/tekomi-license-keys
```

Lệnh này tạo 2 file trong `~/tekomi-license-keys/`:
- `ed25519_private.pem` — quyền 600 (chỉ bạn đọc được). **Đây là file quan trọng nhất của toàn bộ hệ
  thống license.** Mất file này = không bao giờ cấp lại được license hợp lệ cho khách cũ bằng khóa đó
  nữa (phải xoay khóa, xem mục 6).
- `ed25519_public.pem` — file này an toàn để sao chép đi khắp nơi, kể cả vào image Docker.

### Sao lưu private key ngay sau khi tạo

Làm **cả hai** việc sau, ngay lập tức:

1. **Mã hóa và sao lưu offline**: chép `ed25519_private.pem` vào một USB rời, hoặc mã hóa bằng GPG rồi
   lưu vào một chỗ bạn kiểm soát (ví dụ một ổ đĩa mã hóa, hoặc trình quản lý mật khẩu hỗ trợ file đính
   kèm — 1Password, Bitwarden...). Không lưu dạng chưa mã hóa trên Google Drive/Dropbox thông thường.
   ```bash
   gpg -c ~/tekomi-license-keys/ed25519_private.pem   # hỏi passphrase, tạo ra ed25519_private.pem.gpg
   ```
2. **Ghi lại passphrase đó ở một nơi khác** với nơi lưu file `.gpg` (ví dụ: file trong USB, passphrase
   trong trình quản lý mật khẩu). Nếu chỉ một người biết passphrase, cân nhắc chia sẻ một bản sao cho
   người bạn tin tưởng thứ hai (đồng sáng lập, CTO...) — nếu bạn vắng mặt, công ty vẫn cấp license được.

## 3. Cấp license cho một partner mới — quy trình đầy đủ

### Bước 1 — Build image cho partner

Build theo [Dockerfile.onprem](../../docker/Dockerfile.onprem), dùng **public key** (không phải
private key) làm secret lúc build:

```bash
docker build -f docker/Dockerfile -t tekomi-connect:base .
docker build -f docker/Dockerfile.onprem \
  --build-arg BASE_IMAGE=tekomi-connect:base \
  --secret id=license_pubkey,src=~/tekomi-license-keys/ed25519_public.pem \
  -t tekomi-connect:onprem .
```

Đẩy image này lên Docker Hub (registry **private**, kèm token chỉ-đọc riêng cho lần giao này — xem
mục 5).

### Bước 2 — Lấy `installation_id` từ máy partner

Sau khi partner (hoặc bạn, lúc setup hộ) chạy `docker compose up` lần đầu, lấy id bằng một trong hai
cách:

```bash
docker compose exec rails bin/rails licensing:installation_id
```

hoặc mở trình duyệt vào `http://<domain-của-partner>/` — trang "License required" hiện sẵn
`Installation ID`.

### Bước 3 — Bạn phát hành file license

```bash
ruby tools/license-issuer/license_tool.rb issue \
  --key ~/tekomi-license-keys/ed25519_private.pem \
  --customer "Tên khách hàng" \
  --installation-id inst_xxxxxxxx \
  --plan pro \
  --months 12 \
  --grace-days 7 \
  --features channel_website,channel_zalo_oa,reports \
  --accounts 5 --agents 50 --inboxes 30 --messages 100000 \
  --out "ten-khach-hang.lic"
```

Tham số hay chỉnh:
- `--months`: số tháng hiệu lực. Hết hạn + `--grace-days` → hệ thống partner **dừng hoàn toàn**.
- `--accounts/--agents/--inboxes/--messages`: bỏ qua tham số nào thì tham số đó **không giới hạn**.
- `--features '*'`: mở hết tính năng; hoặc liệt kê rõ, ví dụ `channel_website,channel_zalo_oa`.
- `--bind-domain chat.khachhang.vn`: (tùy chọn) khóa license vào đúng domain đó — nếu partner đổi
  domain mà chưa báo bạn, license sẽ bị từ chối. Chỉ dùng khi bạn chắc domain không đổi.

Gửi file `.lic` này cho partner qua kênh họ đã xác thực (email công ty, không qua kênh công khai).

### Bước 4 — Partner (hoặc bạn) cài license

Trong Super Admin của họ → mục **License** → dán nội dung hoặc tải file lên. Hoặc:

```bash
docker compose exec rails bin/rails "licensing:install[/path/ten-khach-hang.lic]"
```

### Bước 5 — Bạn tạo tài khoản (tenant) đầu tiên cho họ

Partner **không tự tạo được tenant** — chỉ bạn (vendor) làm việc này:

```bash
docker compose exec rails bin/rails "licensing:create_account[Tên công ty,sub.domain-cua-ho.vn,admin@ho.vn,Tên admin]"
```

Lệnh in ra mật khẩu tạm — gửi cho họ qua kênh an toàn, yêu cầu đổi ngay lần đăng nhập đầu.

**Lưu ý**: nếu partner tự bấm "Setting up for the first time?" trên trang License required để tự tạo
tài khoản đầu tiên (không qua bạn), hệ thống vẫn cho phép — nhưng **chỉ một lần duy nhất**, trước khi
có license nào được cài. Sau khi đã cài 1 license (dù license đó sau này hỏng), đường này đóng lại.

## 4. Gia hạn license cho khách cũ

Chỉ cần lặp lại Bước 3 (phát hành file mới, `--months` mới, cùng `--installation-id` cũ) rồi gửi cho
họ cài đè lên (Super Admin → License → dán license mới). Không cần build lại image, không cần
`docker compose`.

## 5. Kiểm tra trước khi gửi image hoặc license cho ai

- [ ] Token Docker Hub bạn đưa cho đợt giao này là **token riêng, chỉ đọc**, không phải token quản trị
      tài khoản Docker Hub của bạn.
- [ ] Sau khi họ pull xong, **thu hồi (revoke) token đó** — mỗi lần giao dùng 1 token mới.
- [ ] Bạn chưa từng gửi `ed25519_private.pem` qua email, chat hay bất kỳ đâu ngoài máy bạn.
- [ ] File `.lic` gửi cho đúng domain/email mà khách đã xác thực với bạn, không qua kênh công khai.

## 6. Khi nào cần "xoay khóa" (key rotation)

Xoay khóa khi: bạn nghi private key bị lộ, hoặc đổi quy trình bảo mật định kỳ (khuyến nghị: 1-2 năm).

1. Tạo cặp khóa **mới** (mục 2), đặt tên khác để phân biệt, ví dụ `~/tekomi-license-keys-2027/`.
2. Build image on-prem mới, lần này copy **cả 2** public key (cũ và mới) vào `config/licensing/` của
   image (sửa `Dockerfile.onprem` thêm một `--secret` thứ hai, hoặc copy thủ công 2 file `.pem`).
   Image này chấp nhận license ký bởi **cả khóa cũ lẫn khóa mới** — khách chưa cập nhật vẫn chạy bình
   thường.
3. Từ giờ, license mới phát hành ký bằng khóa **mới**.
4. Sau khi mọi khách đã nâng cấp lên image có cả 2 khóa VÀ đã nhận license ký lại bằng khóa mới, build
   một phiên bản tiếp theo **chỉ còn khóa mới** — lúc này mới thật sự "khóa cũ hết hiệu lực".
5. Hủy an toàn mọi bản sao của khóa private cũ sau khi chắc chắn không còn ai dùng khóa đó nữa.

## 7. Nếu bạn làm mất private key

- Không có cách "khôi phục" — đây là đặc tính của chữ ký số, không phải giới hạn công cụ.
- Khách hàng **đang chạy** không bị ảnh hưởng ngay (license của họ vẫn hợp lệ cho đến khi hết hạn).
- Nhưng bạn **không cấp license mới hay gia hạn được nữa bằng khóa đó**. Phải: tạo khóa mới (mục 2),
  build và gửi lại image mới cho **từng khách hiện có** (mục 6, bước 2-3), rồi cấp lại license cho họ
  bằng khóa mới trước khi license cũ của họ hết hạn.
- Đây là lý do mục 2 (sao lưu ngay sau khi tạo khóa) quan trọng hơn mọi bước khác trong tài liệu này.
