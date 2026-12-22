# Triển khai miConnect lên VPS (vào thẳng VPS, không qua proxy Cloudflare)

```
Người dùng ──https :443──► miconnect.vn / <tenant>.miconnect.vn   (DNS only, trỏ thẳng IP VPS)
                               │
                               ▼
VPS  Nginx :443 (Let's Encrypt wildcard, gzip, giới hạn request)
                               │
                               ▼
     127.0.0.1:5680 ──► container rails:4000
```

- Cổng mở ra internet: **443** (web) và **24700** (SSH, chỉ IP VPN công ty). Không mở 80.
- `rails` chỉ publish `127.0.0.1:5680`. Docker bỏ qua ufw, nên **không bao giờ** publish port không có `127.0.0.1:`.
- Postgres, Redis chỉ nghe nội bộ (xem phần Postgres trong lịch sử cài đặt).
- Vì sao không dùng proxy Cloudflare: gói miễn phí phục vụ người dùng Việt Nam từ Singapore, mỗi request đi vòng
  VN → SIN → VN, chậm thêm ~0,5 giây.

## 1. Cloudflare (chỉ dùng làm DNS)

**DNS → Records**, tất cả để **DNS only (mây xám)**:

| Type | Name | Content |
|------|------|---------|
| A | `@` (miconnect.vn) | `<IP VPS>` |
| A | `*` (*.miconnect.vn) | `<IP VPS>` |

Bản ghi `*` phục vụ mọi tenant (`tkc.miconnect.vn`, …). Không tạo bản ghi riêng cho tenant: bản ghi riêng sẽ được ưu tiên hơn `*`.

**API token cho certbot** (My Profile → API Tokens → Create Token → mẫu *Edit zone DNS*):
quyền `Zone · DNS · Edit`, zone `miconnect.vn`, *Client IP filtering* = IP VPS, không hết hạn.

## 2. VPS (lần đầu)

```bash
# Token Cloudflare (dán khi được hỏi, không hiện ra màn hình)
mkdir -p /root/.secrets && chmod 700 /root/.secrets
read -rsp "Token: " T && echo && printf 'dns_cloudflare_api_token = %s\n' "$T" > /root/.secrets/cloudflare.ini && chmod 600 /root/.secrets/cloudflare.ini && unset T

# Chứng chỉ wildcard Let's Encrypt (xác minh qua DNS, không cần cổng 80; tự gia hạn bằng certbot.timer)
apt install -y nginx certbot python3-certbot-dns-cloudflare
certbot certonly --non-interactive --agree-tos --register-unsafely-without-email \
  --dns-cloudflare --dns-cloudflare-credentials /root/.secrets/cloudflare.ini --dns-cloudflare-propagation-seconds 30 \
  --cert-name miconnect.vn -d miconnect.vn -d "*.miconnect.vn" \
  --deploy-hook "nginx -t && systemctl reload nginx"

# Site Nginx
rm -f /etc/nginx/sites-enabled/default
cp ~/miConnect/deployment/vps/nginx/miconnect.conf /etc/nginx/sites-available/miconnect.conf
ln -sf /etc/nginx/sites-available/miconnect.conf /etc/nginx/sites-enabled/miconnect.conf
nginx -t && systemctl reload nginx

# Firewall
ufw allow 443/tcp comment "web"

# fail2ban: chặn IP đăng nhập sai 10 lần / 10 phút trong 1 giờ
cp ~/miConnect/deployment/vps/fail2ban/filter.d/miconnect-login.conf /etc/fail2ban/filter.d/
cp ~/miConnect/deployment/vps/fail2ban/jail.d/miconnect-login.conf /etc/fail2ban/jail.d/
fail2ban-client reload && fail2ban-client status miconnect-login
```

## 3. App

```bash
cd ~/miConnect
cp .env.example .env && chmod 600 .env   # điền DB, Redis, secret...
# FRONTEND_URL=https://miconnect.vn
# FORCE_SSL=true
# TENANT_BRANDING_BASE_DOMAIN=miconnect.vn
docker compose -f docker-compose.production.yaml up -d --build
```

## Subdomain cho tenant

- Mỗi account có `subdomain` là **hostname đầy đủ** (vd `tkc.miconnect.vn`), sửa trong Super Admin → Accounts.
  Nhân viên account đó chỉ đăng nhập được ở đúng hostname này.
- Tenant Branding Profile chỉ lưu giao diện (tên, màu, logo). App **không** tạo bản ghi DNS:
  bản ghi `*.miconnect.vn`, chứng chỉ wildcard và `server_name *.miconnect.vn` đã bao mọi subdomain.

## 4. Kiểm tra

```bash
ufw status                                        # 443 + 24700 (VPN)
ss -tulpn | grep -vE '127\.0\.0\.|\[::1\]'        # chỉ 443, 24700 (+ 68/udp DHCP)
docker ps --format '{{.Names}}\t{{.Ports}}'       # không có 0.0.0.0:
curl -sI https://miconnect.vn/app/login | grep -iE "^HTTP|server"   # 200, không có "server: cloudflare"
certbot renew --dry-run                           # gia hạn thử
```

## Deploy bản mới

```bash
cd ~/miConnect && git pull --ff-only
docker compose -f docker-compose.production.yaml build rails sidekiq
docker compose -f docker-compose.production.yaml run --rm rails bundle exec rails db:migrate
docker compose -f docker-compose.production.yaml up -d rails sidekiq zalo
```
Sửa cấu hình trong repo rồi commit/push, không sửa tay trên VPS.
