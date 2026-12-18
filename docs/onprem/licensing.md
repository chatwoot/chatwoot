# License on-prem (Tekomi Connect)

## Mô hình
- License là một file ký **Ed25519**, kiểm tra **offline**. Chỉ vendor giữ private key; build on-prem chứa public key tại `config/licensing/ed25519_public.pem` (có file này thì bắt buộc license, không có thì bản SaaS/dev chạy như cũ).
- License gắn với `installation_id` (sinh lần đầu, lưu DB). Có thể ràng buộc thêm `domain`, `hostname`, `machine_id` (tùy chọn, khi phát hành).
- Hết `expires_at + grace_days` → **toàn bộ hệ thống dừng** (HTTP 402, job nền dừng). Chỉ còn `/health` và `/super_admin` để cài license mới. Dữ liệu không bị xóa.
- Partner **không tự tạo tenant**: đăng ký công khai và form tạo account trong Super Admin bị tắt; vendor tạo bằng `rake licensing:create_account`.
- Giới hạn trong license: `accounts`, `agents`, `inboxes`, `messages` (tin gửi đi, theo tháng UTC); `features` (danh sách kênh/tính năng, `*` = tất cả).
- Heartbeat là tùy chọn: chỉ chạy khi đặt `LICENSE_HEARTBEAT_URL`. Chỉ gửi số liệu tổng hợp; phản hồi chỉ được nhận nếu là license ký hợp lệ.
- Mốc thời gian lớn nhất (`high_water_at`) chống lùi đồng hồ; mọi thay đổi license được ghi vào audit log nối chuỗi hash (`rake licensing:status` kiểm tra). **Giả định: partner không có quyền truy cập DB** (không publish cổng Postgres).
- **Lần đầu cài đặt (onboarding)**: trước khi có license nào, hệ thống vẫn cho tạo **đúng 1 tài khoản admin đầu tiên** qua trang `/installation/onboarding` (trang "License required" có link tới đó). Ngay khi đã từng cài 1 license (kể cả license đó sau này hỏng/hết hạn), lối này đóng lại vĩnh viễn — từ đó mọi tenant khác phải qua `rake licensing:create_account`.
- **Xoay khóa (key rotation)**: build chấp nhận **mọi** file `.pem` trong `config/licensing/`, không chỉ 1 file cố định. Muốn đổi khóa ký: thêm khóa public mới vào thư mục đó (giữ khóa cũ), phát hành bản build mới; khi mọi partner đã chuyển sang license ký bằng khóa mới, mới bỏ khóa cũ ra khỏi lần build sau.
- Xem thêm: [key-management.md](key-management.md) — hướng dẫn tạo, lưu trữ, sao lưu và xoay khóa ký, dành cho người vận hành không phải kỹ sư.

## Quy trình
Vendor (một lần): `ruby tools/license-issuer/license_tool.rb keygen --out ~/keys` — giữ private key ngoài mọi image; copy public key vào build on-prem.

Partner → lấy `rake licensing:installation_id` (hoặc xem trang Super Admin → License) và gửi cho vendor.

Vendor phát hành (ví dụ 12 tháng):

```bash
ruby tools/license-issuer/license_tool.rb issue --key ~/keys/ed25519_private.pem \
  --customer "ACME" --installation-id inst_xxx --plan pro --months 12 --grace-days 7 \
  --features channel_website,channel_zalo_oa,reports --accounts 5 --agents 50 --inboxes 30 --messages 100000 \
  [--bind-domain chat.acme.vn] [--bind-hostname h] [--bind-machine-id <id>] --out acme.lic
```

Partner cài: Super Admin → License → upload file, hoặc `rake "licensing:install[/path/acme.lic]"`. Mỗi tiến trình Ruby (Puma, Sidekiq, rake) tự cache trạng thái license tối đa 60 giây (`CACHE_TTL`); cài license mới qua rake không làm các tiến trình Puma/Sidekiq đang chạy đổi trạng thái ngay lập tức — nếu đang bị khóa, hệ thống tự mở khóa trong vòng tối đa 60 giây sau, không cần khởi động lại.
Kiểm tra: `rake licensing:status`. Vendor tạo tenant: `rake "licensing:create_account[Tên,sub.domain.vn,admin@x.vn,Tên Admin]"`.

## Trạng thái
`active` → `expiring` (≤14 ngày, có banner) → `grace` (banner đỏ, vẫn chạy) → `expired` (dừng hẳn). Ngoài ra: `missing`, `invalid`, `mismatch`, `not_yet_valid` (đều chặn).
