# PLAN — BTNET Member App (App đặt hàng cho Thành viên)

> Trạng thái: **DRAFT — chờ Arch Lead review** · Ngày: 2026-07-14
> Nguồn: `docs/BRD_App_Thanhvien_v1.0 (3).docx` · Tham chiếu app: `antigravity/btnet_saleman` · Backend: `ai/lilog1` (module `btnet`)
>
> Theo quy tắc: **Spec trước khi code**. Tài liệu này là spec tổng để review; chưa viết code cho tới khi Arch Lead approve.

---

## 1. Mục tiêu & phạm vi

App di động (iOS + Android, Flutter) cho **thành viên kênh phân phối B2B** tự đặt hàng: catalog → giỏ hàng → đặt hàng → theo dõi đơn → công nợ → tích điểm/loyalty. Backend là **lilog** (đóng vai ERP/DMS — nguồn sự thật duy nhất).

**Khác biệt cốt lõi so với app Saleman** (phải nắm trước khi thiết kế):

| Khía cạnh | Saleman (hiện có) | Member (mới) |
|---|---|---|
| Người đăng nhập | Nhân viên (`user` / `bt.saleman`) | **Thành viên = khách hàng (`wh.customer`)** — đăng nhập bằng SĐT + mật khẩu |
| Nguồn dữ liệu | Offline-first (drift local DB, sync) | **Online-first** — gọi API real-time, KHÔNG lưu bản sao master (BRD §3.3). Chỉ cache ảnh/mô tả/FAQ |
| Phân quyền dữ liệu | Theo nhân viên/kho | **Nhóm thành viên × Khu vực** (KA/Sỉ buôn/Sỉ cá nhân/Shop) × (Phú Thọ/Đà Nẵng) |
| Chọn khách | Saleman chọn KH để tạo đơn | Đơn luôn của chính thành viên đăng nhập |
| Giỏ hàng | 1 giỏ | **Giỏ tách theo khu vực** (BRD §4.4) |

**Ngoài phạm vi giai đoạn này** (BRD §1.3): app cho sales (đã có), back-office portal, xây mới ERP/DMS, B2C.

---

## 2. Kiến trúc tổng thể

```
┌─────────────────────────────┐        POST /api/v1/bt.member/<method>
│  BTNET Member App (Flutter)  │  ───►  POST /api/v1/bt.product/<method>
│  online-first, cache ảnh/FAQ │        POST /api/v1/login | /refresh-token
└─────────────────────────────┘
                 │  JWT (Bearer) — passport
                 ▼
┌──────────────────────────────────────────────────────────────┐
│  lilog (ERP/DMS)  ·  module `btnet`                            │
│  model bt.member.*  → tái dùng: sale.order, bt.product,        │
│  wh.customer, sale.customer.group, loyalty.*, accounting/lia.* │
└──────────────────────────────────────────────────────────────┘
```

- Tái dùng **hạ tầng API sẵn có**: dispatcher `/api/v1/:model/:method` ([modules/api/index.js:155](../../lilog1/modules/api/index.js)), JWT/basic auth, rate-limit, idempotency, envelope v1/v2. **KHÔNG tạo integration pattern mới** → tuân thủ Hard Rule #10 (chỉ REST/Queue/ETL).
- Đơn hàng member đi thẳng vào `sale.order` (như saleman) — nhưng gắn `meta.channel = 'bt.member'` để phân biệt kênh, phục vụ loyalty condition & báo cáo.
- ✅ **ĐÃ CHỐT: dùng API v2** (`/api/v2/...`, envelope `{data, error, meta}`) cho app mới. v1 là legacy sẽ deprecate → app member (client mới) không đẻ thêm client v1.

---

## 3. Backend — module `btnet` (lilog)

### 3.1 Model đề xuất (nhiều model `bt.*` cho dễ quản lý, theo yêu cầu)

Mỗi model 1 responsibility (coding-style), đăng ký trong [modules/btnet/index.js](../../lilog1/modules/btnet/index.js) `models[]`:

| Model | Trách nhiệm | Method chính (endpoint `/bt.member.*/<method>`) |
|---|---|---|
| `bt.member` | Hồ sơ + context (nhóm, khu vực), hạn mức, công nợ tổng quan | `profile`, `regions`, `set_region`, `update_profile`, `credit_summary` |
| `bt.member.catalog` | Danh mục theo khu vực × nhóm, chi tiết SP | `products`, `product_detail`, `categories`, `search` |
| `bt.member.cart` | Giỏ hàng theo khu vực, preview (tạm tính, KM, tồn) | `get_cart`, `set_line`, `preview`, `reorder` |
| `bt.member.order` | Đặt hàng, theo dõi, lịch sử | `create_order`, `orders`, `read_order`, `cancel_order`, `statuses` |
| `bt.member.promotion` | Chương trình KM áp cho member | `list`, `applied` |
| `bt.member.loyalty` | Ví điểm, sổ cái, hạng, đổi quà | `wallet`, `history`, `tier`, `rewards`, `redeem` |
| `bt.member.finance` | Công nợ chi tiết, hạn thanh toán, HĐĐT | `debts`, `invoices` |
| `bt.member.support` | FAQ, hotline, sales phụ trách | `faq`, `contacts` |
| `bt.member.notification` | Hộp thư trong app, đánh dấu đã đọc, đăng ký FCM | `inbox`, `mark_read`, `register_device`, `prefs` |

> ✅ **ĐÃ CHỐT: tách đủ 9 model** (không gộp) — mỗi model 1 responsibility, dễ quản lý & mở rộng, đúng coding-style "mỗi file 1 responsibility".

### 3.2 Mapping endpoint `/bt.saleman/*` → `/bt.member/*`

Tái dùng logic saleman ở mức **lib/service dùng chung**, KHÔNG copy-paste (DRY). Nhiều method chỉ khác: (a) chủ thể là chính member thay vì saleman-chọn-KH, (b) lọc theo nhóm×khu vực, (c) không có phần đi tuyến/chấm công/giám sát.

| Saleman (bt.saleman) | Member (bt.member.*) | Ghi chú thay đổi |
|---|---|---|
| `profile` | `bt.member/profile` | Trả nhóm, (các) khu vực, hạn mức, công nợ tổng — của chính member |
| — | `bt.member/regions`, `set_region` | **MỚI** — chọn/đổi khu vực đang xem (ACC-09) |
| `bt.product/search_by_sale_price` | `bt.member.catalog/products` | Bơm sẵn `sale_price` + `owner`(khu vực) từ context, member không tự truyền |
| `bt.product/search` | `bt.member.catalog/search` | Lọc theo danh mục khu vực + bảng giá nhóm |
| `preview` | `bt.member.cart/preview` | `customer` = chính member (không nhận từ client) |
| `create_order` | `bt.member.order/create_order` | Ép `customer`, `owner`, `sale_price` theo context; `meta.channel='bt.member'` |
| `orders` | `bt.member.order/orders` | Ép domain `customer = me` |
| `read_order` | `bt.member.order/read_order` | Chặn đọc đơn của KH khác (isolation) |
| `cancel_order` | `bt.member.order/cancel_order` | Chỉ hủy khi chưa qua mốc khóa (BRD §4.6) |
| `report` | `bt.member.order/summary` | Doanh số của chính member |
| `customers`, `customer_groups`, `today_route`, `routes`, `checkin*`, `attendance*`, `monitor*`, `timesheet`, `my_kpi`, `staff_locations` | **BỎ** | Nghiệp vụ saleman, không áp dụng member |
| — | `bt.member.loyalty/*`, `finance/*`, `promotion/*`, `support/*`, `notification/*` | **MỚI** — tái dùng module `loyalty`, `accounting/liabilities` |

### 3.3 Xác thực thành viên — ✅ ĐÃ CHỐT: Phương án A

BRD: tài khoản do ERP/DMS tạo, sales cấp SĐT + mật khẩu ban đầu; đăng nhập bằng **SĐT + mật khẩu**; bắt buộc đổi mật khẩu lần đầu; nhớ đăng nhập + sinh trắc học (ACC-01..05).

Hiện tại login lilog dựa trên model `user`. Member là `wh.customer`.

**Phương án A (đã chọn):** Tạo tài khoản `user` "member-flavored" liên kết `wh.customer` (cột `customer_id` + role `member`), đăng nhập bằng SĐT (username = phone). → Tái dùng nguyên passport/JWT/refresh-token/idempotency, ít rủi ro nhất.

Cần làm ở MVP:
- Model `bt.member.account` (hoặc mở rộng `user` + cột `customer_id`), flow provisioning từ sales/ERP.
- Đăng nhập SĐT + mật khẩu; **bắt buộc đổi mật khẩu lần đầu**; tự đổi mật khẩu bất kỳ lúc nào.
- Chính sách độ mạnh mật khẩu; **khóa tạm sau N lần sai liên tiếp**.
- Nhớ đăng nhập (token trong Keychain/Keystore) + mở khóa sinh trắc học; thu hồi phiên khi tài khoản bị khóa.

**Hoãn sang giai đoạn sau (không làm ở MVP):**
- **Quên mật khẩu qua OTP SMS** (ACC-04) → cần dịch vụ SMS brandname. MVP: reset mật khẩu do sales/ERP thực hiện thủ công (đúng mô hình "sales cấp mật khẩu ban đầu").

→ Có thể cần **ADR** (thay đổi identity/tenant model) — xác nhận với Arch Lead.

### 3.4 Multi-tenant / phân quyền dữ liệu (Zero-tolerance)

- **Discriminator**: mọi query member phải lọc theo `customer_id` (chính member) + `nhóm` + `khu vực đang chọn`. Enforce ở **repository/model layer**, handler không cần nhớ (theo multi-tenant rules).
- **Test isolation 100%** (bắt buộc trước go-live): member A KHÔNG đọc được đơn/công nợ/điểm/đơn giá của member B; không thấy SKU/giá ngoài khu vực×nhóm của mình.
- Giá/công nợ/tồn/điểm: **lấy mới khi hiển thị + kiểm tra lại khi gửi đơn** (BRD §3.3, §4.10). App không tự tính lại.

### 3.5 Mô hình "Khu vực (tỉnh)" — ✅ ĐÃ CHỐT: thêm entity `bt_region` (module `btnet`)

Khu vực/tỉnh chưa là chiều catalog first-class trong lilog. **Quyết định:** tạo entity canonical mới `bt_region` do module `btnet` sở hữu (đúng Hard Rule #9 — 1 owner/entity), + các bảng ánh xạ. Bảng giá **Khu vực × Nhóm** (BRD §3.2 khuyến nghị 2×4 = 8 bảng giá) **KHÔNG dựng cơ chế giá mới** — chỉ ánh xạ sang `sale_price` (price list) sẵn có.

> ⚠️ Thêm canonical entity mới ⇒ **bắt buộc ADR** (Hard Rule + rule "thêm canonical entity → cần ADR"). Migration file có version (node-pg-migrate), idempotent (`IF NOT EXISTS`), FK + `created_at` có index.

**Schema đề xuất** (theo convention module: integer PK `id`, `timestamptz`, FK `references`):

| Bảng | Vai trò | Cột chính |
|---|---|---|
| `bt_region` | Danh sách khu vực/tỉnh triển khai (Phú Thọ, Đà Nẵng…) | `id`, `code` (unique), `name`, `status`, `created_at`, `updated_at` |
| `bt_region_product` | Danh mục theo khu vực (SKU bán ở tỉnh nào) + tồn theo tỉnh | `region_id`→`bt_region`, `product_id`→`product`, `status`, `available`/`instock`; unique `(region_id, product_id)` |
| `bt_member_region` | Thành viên × khu vực (nhiều-nhiều, BRD §3.2) | `customer_id`→`wh_customer`, `region_id`→`bt_region`; unique `(customer_id, region_id)` |
| `bt_region_group_price` | Ánh xạ (Khu vực × Nhóm) → bảng giá `sale_price` sẵn có; hiệu lực theo thời gian | `region_id`→`bt_region`, `group_id`→`sale_customer_group`, `sale_price_id`→`sale_price`, `from_date`, `to_date`; unique `(region_id, group_id, from_date)` |

**Logic phân giải khi member mở app** (BRD §3.2): đọc `nhóm` + `khu vực đang chọn` → danh mục = `bt_region_product` (status kinh doanh) → giá = `bt_region_group_price` khớp (region, group) đang hiệu lực → tồn theo tỉnh từ `bt_region_product`. Chỉ hiện SKU vừa thuộc danh mục vừa có dòng giá.

**Nguồn nạp dữ liệu:** `bt_region_product`, `bt_region_group_price`, `bt_member_region` được ETL/import từ ERP/DMS (không nhập tay — Pipeline = Code). Nếu nạp từ nguồn ngoài, bổ sung 4 source-tracking fields (`source_id`, `ingested_at`, `source_type`, `quality_score`) + `external_id` để import idempotent (như `bt_saleman_route`).

> ✅ **PK convention — ĐÃ CHỐT: integer PK.** Theo đúng convention module `btnet`/lilog (`id: 'id'` → serial integer) để join/FK nhất quán với `account`, `wh_customer`, `product`, `sale_price`, `sale_customer_group`. Đây là ngoại lệ có chủ đích so với rule chung "UUID PK cho bảng mới" — lý do: toàn bộ hệ hiện hữu dùng integer, ép UUID sẽ lệch FK. **Ghi vào ADR** như một quyết định được duyệt.

### 3.6 Cấu hình 4 nhóm thành viên (N1–N4) — ✅ ĐÃ CHỐT: config, không hardcode

4 nhóm thành viên (KA / Sỉ buôn / Sỉ cá nhân / Shop) **KHÔNG hardcode** ID — làm **chức năng cấu hình** ánh xạ 4 slot N1–N4 → `sale.customer.group` nào (mở rộng thêm nhóm sau chỉ là sửa config, không sửa code — đúng nguyên tắc "tenant config trong settings table, không hardcode").

**Theo precedent module btnet** (`bt.saleman.customer_group`, `bt.saleman.segments` lưu ở `res.setting` + màn admin sửa):

- **Setting** `bt.member.groups` (category `bt.member`, lưu ở `res.setting` dạng JSON):
  ```json
  [
    { "code": "N1", "label": "KA",          "group_id": 155 },
    { "code": "N2", "label": "Sỉ buôn",     "group_id": 156 },
    { "code": "N3", "label": "Sỉ cá nhân",  "group_id": 157 },
    { "code": "N4", "label": "Shop",        "group_id": 158 }
  ]
  ```
  Khai báo default trong `root.install()` của module btnet ([index.js](../../lilog1/modules/btnet/index.js)) như các setting `bt.saleman.*` hiện có.
- **Màn admin cấu hình** (web, trong module btnet): mỗi slot N1–N4 chọn 1 `sale.customer.group` từ dropdown + label hiển thị. Dùng pattern controller + pug như màn `segments` (`bt.saleman.segments`). Chỉ user có quyền `bt_manage` sửa; ghi **audit log** (tenant config → bắt buộc audit).
- **Nghiệp vụ**: `group_id` chính là khóa `nhom_id` trong `bt_region_group_price` (§3.5) → không cần indirection ở bước phân giải giá. Config N1–N4 dùng để: (a) app hiển thị đúng 4 nhóm + label, (b) xác định nhóm của member (từ nhóm KH của `wh.customer`) để áp bảng giá & tỉ lệ tích điểm đúng, (c) validate 1 member thuộc đúng 1 nhóm hợp lệ.

### 3.7 Push notification (FCM) — ✅ ĐÃ CHỐT: Firebase Cloud Messaging

Backend lilog **chưa có** tích hợp FCM/push (chỉ có `sys.notification` cho hộp thư in-app). Vậy phần push-to-mobile là **tích hợp mới**, chia 2 lớp:

- **Hộp thư in-app** (`bt.member.notification/inbox`, `mark_read`): **tái dùng pattern `sys.notification`** (đã có `mine()`, `mark_read()`) — model riêng cho member để giữ isolation, hoặc mở rộng `sys.notification` với discriminator.
- **Gửi push qua FCM** (mới):
  - Thêm dependency server `firebase-admin` (Node) → **xin duyệt dependency** (AI-governance). Service account key đọc từ `process.env` (không hardcode/commit).
  - `bt.member.notification/register_device` lưu **FCM device token** theo member (bảng `bt_member_device`: `customer_id`, `token`, `platform`, `updated_at`; unique token) → idempotent theo token.
  - **Push chỉ trigger SAU commit** qua event/queue (coding-style: side-effect sau commit). Sự kiện sinh từ đổi trạng thái đơn trong `sale.order`, KM mới, lịch nhắc công nợ → BullMQ job gọi FCM. Consumer **idempotent** (dùng `event_id`).
  - iOS: FCM route qua APNs → cần **APNs key** nạp lên Firebase Console (không cần code riêng APNs).
  - Nhắc công nợ chỉ gửi tới **chủ tài khoản** đã đăng ký; **giới hạn tần suất/gộp** theo loại (BRD §4.8).
- **App (Flutter)**: `firebase_messaging` + `firebase_core`; xin quyền thông báo; gửi token lên `register_device`; bật/tắt theo loại (`prefs`).

### 3.8 Các nguồn dữ liệu khác (tái dùng, không xây mới)

1. **Loyalty**: module `loyalty` đã có ledger điểm/tier/reward → facade tái dùng, không xây mới. Tỉ lệ tích điểm theo nhóm cấu hình trong `loyalty` (không trùng lặp ở btnet).
2. **Công nợ**: `accounting/liabilities` (`lia.customer`, `lia.report.*`) → nguồn cho `finance/debts`.

---

## 4. Frontend — Flutter app (`btnet-member-app`)

### 4.1 Scaffold & tái dùng từ saleman

Tái dùng nguyên (copy có chọn lọc, chỉnh brand):
- `services/api_client.dart` (single-flight refresh token), `token_storage.dart`, `session_manager.dart`, `device_info_service.dart`, `biometric_service.dart`, `config/app_config.dart` (3 môi trường LAB/STAGING/PROD, release khóa prod).
- Cấu trúc: `lib/{config,services,models,providers,screens,widgets,layouts,utils}`. Mỗi domain 1 service (singleton) làm tầng gọi API; **Riverpod provider** cho global state (khu vực đang chọn, giỏ theo khu vực, session/hồ sơ/nhóm), `setState` cho UI cục bộ. Đổi khu vực → catalog/giá/giỏ tự refresh qua provider (không setState thủ công từng màn).

**Bỏ** khỏi member app: `sync/`, `db/` (drift offline), screens `route/visit/attendance/monitor/offroute/survey` — vì member là online-first, không đi tuyến.

### 4.2 Màn hình theo tính năng (MVP trước)

| Nhóm | Màn hình | BRD |
|---|---|---|
| Auth | Login (SĐT+MK), đổi MK lần đầu, quên MK (OTP), sinh trắc học, chọn khu vực | §4.1 |
| Catalog | Danh mục theo ngành hàng, tìm/lọc/sắp xếp, nhãn Mới/KM/Bán chạy | §4.2 |
| PDP | Chi tiết SP: gallery ảnh, thông số, bậc giá, tồn, thêm vào giỏ | §4.3 |
| Cart/Order | Giỏ theo khu vực, MOQ/bội số, đặt nhanh/đặt lại, combo, tạm tính, gửi đơn | §4.4 |
| Promotion | DS chương trình KM, KM tự áp, quà tặng | §4.5 |
| Tracking | DS đơn + lọc, chi tiết đơn, lịch giao, lịch sử, đặt lại | §4.6 |
| Finance | Công nợ tổng + chi tiết, hạn mức, sắp/quá hạn (xem) | §4.7 |
| Notification | Push (FCM/APNs), hộp thư, bật/tắt theo loại | §4.8 |
| Loyalty | Ví điểm, số dư, lịch sử tích/tiêu, hạng | §4.10, §4.11 |
| Support | FAQ, hotline, Zalo OA, sales phụ trách | §4.12 |

### 4.3 Phụ thuộc mới cần (so với saleman)
- State management: `flutter_riverpod` (Q7).
- Push: `firebase_messaging` (+ `firebase_core`), APNs. → **Xin duyệt dependency** (AI-governance: không tự thêm dep).
- Ảnh gallery/zoom: `cached_network_image`, `photo_view`.
- (P2) Thanh toán: SDK VNPay/Momo/ZaloPay/QR; HĐĐT (Viettel/VNPT/MISA).

---

## 5. Lộ trình theo giai đoạn (bám BRD §5)

**MVP (GĐ1)** — app dùng được ngay:
- BE: `bt.member` (profile/region), `catalog`, `cart` (preview), `order` (create/track/history), `finance/debts` (xem), `loyalty/wallet` (xem điểm), `support`, `notification` (push đơn/KM/nhắc nợ), auth member (login/đổi MK/OTP/biometric).
  - Auth (A): login SĐT+MK, **đổi MK lần đầu**, tự đổi MK, khóa sau N lần sai, nhớ đăng nhập + biometric. **KHÔNG có quên-MK-OTP** (reset thủ công qua sales/ERP).
- FE: Auth, Catalog, PDP, Cart/Order, Tracking, Công nợ (xem), Ví điểm (xem), Support, Notification.
- Cần trước go-live: **test tenant isolation 100%**, UAT.

**GĐ2** — tài chính số, đổi quà, loyalty đầy đủ, báo cáo:
- **Quên mật khẩu qua OTP SMS** (ACC-04) — tích hợp SMS brandname.
- Thanh toán online + HĐĐT; đổi quà/voucher + quét QR bao bì tích điểm; quyền lợi theo hạng; báo cáo doanh số/tiến độ thưởng; chặn/duyệt đơn vượt hạn mức.

**GĐ3** — tối ưu & cá nhân hóa: gợi ý SP theo hành vi (đọc Z4 read-only), đặt hàng định kỳ, pre-order, cá nhân hóa trang chủ.

---

## 6. Kiểm thử & Definition of Done

Theo testing rules:
- **Tenant isolation 100%**: mọi query member phải có test cross-member (A không thấy data B) — order, debt, loyalty, catalog/price theo khu vực×nhóm.
- Domain logic ≥ 60%: state machine đơn (chờ duyệt→…→hoàn tất/hủy), MOQ/bội số, redeem điểm (atomic, chống double-spend), phân giải catalog theo nhóm×khu vực.
- API integration ≥ 40%: happy + error path cho từng `bt.member.*` method.
- Regression: mỗi bug fix kèm test reproduce.
- DoD: compile + no lint, coverage đạt ngưỡng, isolation pass, Arch Lead approve, staging smoke, UAT (trước prod).

---

## 7. Rủi ro & câu hỏi mở cần chốt ở review

| # | Vấn đề | Đề xuất |
|---|---|---|
| Q1 | ~~Định danh/đăng nhập member~~ | ✅ **ĐÃ CHỐT: Phương án A** (user liên kết `wh.customer`). OTP quên-MK hoãn sang GĐ2. Xác nhận có cần ADR |
| Q2 | ~~Khu vực (tỉnh) map thế nào~~ | ✅ **ĐÃ CHỐT: thêm entity `bt_region`** + `bt_region_product`/`bt_member_region`/`bt_region_group_price` (§3.5); giá ánh xạ sang `sale_price`; **PK = integer** (theo convention module). Còn lại: **viết ADR** (entity mới + ngoại lệ PK) |
| Q3 | ~~4 nhóm thành viên ↔ `sale.customer.group`~~ | ✅ **ĐÃ CHỐT: làm màn cấu hình** `bt.member.groups` (N1–N4 → `sale.customer.group`), lưu `res.setting`, không hardcode (§3.6). Cần: xác nhận `group_id` thực tế của 4 nhóm với ERP/DMS owner |
| Q4 | ~~Push provider~~ | ✅ **ĐÃ CHỐT: Firebase Cloud Messaging (FCM)** — server `firebase-admin`, iOS route qua APNs (nạp APNs key lên Firebase Console) (§3.7). Cần: **duyệt dependency** `firebase-admin` + `firebase_messaging`, tạo Firebase project/service account. (SMS brandname cho OTP vẫn hoãn GĐ2) |
| Q5 | ~~Granularity model BE~~ | ✅ **ĐÃ CHỐT: tách** — đủ 9 model `bt.member.*` theo §3.1 (mỗi model 1 responsibility), không gộp |
| Q6 | ~~API v1 vs v2~~ | ✅ **ĐÃ CHỐT: v2** (`{data,error,meta}`) |
| Q7 | ~~State management Flutter~~ | ✅ **ĐÃ CHỐT: Riverpod** — store dùng chung cho global state (khu vực đang chọn, giỏ theo khu vực, hồ sơ/nhóm), giữ `setState` cho UI cục bộ. Cần: **duyệt dependency** `flutter_riverpod` |
| Q8 | ~~Cổng thanh toán & HĐĐT~~ | ⏸️ **HOÃN sang GĐ2** (cùng thanh toán online + HĐĐT). Khảo sát nhà cung cấp khi tới GĐ2 |

---

## 7bis. Trạng thái triển khai (cập nhật 2026-07-14)

**✅ Slice 1 — Backend foundation (lilog, module btnet) ĐÃ XONG:**
- ADR: `lilog1/docs/adr/0001-member-auth-user-linked-customer.md`, `0002-bt-region-integer-pk.md`.
- Migrations: `1780000000001_bt-member-region.js` (bt_region, bt_region_product, bt_member_region, bt_region_group_price), `1780000000002_bt-member-account-device.js` (bt_member_account, bt_member_device).
- Lib: `modules/btnet/lib/member_context.js` (chốt isolation + phân giải giá/owner).
- Models: `bt.region`, `bt.region.product`, `bt.region.group.price`, `bt.member.region`, `bt.member.account`, `bt.member.device` (table) + `bt.member`, `bt.member.catalog`, `bt.member.cart`, `bt.member.order`, `bt.member.promotion`, `bt.member.loyalty`, `bt.member.finance`, `bt.member.support`, `bt.member.notification` (facade). Đăng ký trong `index.js` + settings `bt.member.groups`/`point_type`/`hotline`/`zalo_oa`/`faq`.
- Test: `modules/btnet/test/test_member_isolation.js` — **8/8 pass** (isolation cross-member + không đoán giá). Toàn bộ file `node --check` OK, lint sạch.
- Endpoint (v2): `POST /api/v2/bt.member/{profile,regions,set_region,credit_summary}`, `/bt.member.catalog/{products,search,product_detail,categories}`, `/bt.member.cart/{preview,reorder}`, `/bt.member.order/{create_order,orders,read_order,cancel_order,statuses}`, `/bt.member.loyalty/{wallet,history,tier}`, `/bt.member.finance/{summary,debts}`, `/bt.member.promotion/list`, `/bt.member.support/{faq,contacts}`, `/bt.member.notification/{inbox,mark_read,register_device}`.

**✅ Quản lý member (web admin) ĐÃ XONG** — trang "Thành viên" trong module btnet:
- Model `bt.member.admin` (`modules/btnet/models/`): `search` (join account+KH+nhóm+khu vực), `write` (orchestrate tạo/sửa: account + `bt_member_account` + `bt_member_region`, **gán role `bt_member`** — không dùng admin), `reset_password`, `set_active`. Quyền `bt_manage`.
- View `views/member/list.pug` (self-contained Vue: grid + modal form với model-select customer/nhóm/khu vực). Route `/admin/btnet/members` + nav "Thành viên".
- Test `test_member_admin.js` — **6/6 pass** (tạo mới gán role bt_member không admin, buộc đổi MK, chặn SĐT trùng, cập nhật, reset MK, khóa/mở). Toàn suite btnet member: **14/14**.
- ⚠️ Backend đã test + lint sạch; **view Vue cần UI smoke-test** trên admin đang chạy (không chạy được ở đây).

**Follow-up backend (GĐ sau / cần dữ liệu thật):**
- Chạy migration + seed `bt_region`, `bt_region_group_price`, `bt_member_region`, cấu hình `bt.member.groups` (group_id thật) trên lilog.
- Provisioning member account (web admin/ETL): tạo `account` username=SĐT + `bt_member_account`; chức năng sales reset mật khẩu.
- `create_order`: gắn `meta.channel='bt.member'` (hiện delegate bt.saleman); worker BullMQ + firebase-admin gửi push SAU commit; đổi quà/redeem (GĐ2).
- Integration test create_order/preview/catalog trên DB thật (cần seed).

**✅ Slice 2 — App Flutter (foundation) ĐÃ XONG** (`btnet-member-app/`, `flutter analyze`: **No issues found**):
- Hạ tầng: `config/app_config.dart` (v2, release khoá prod), `services/` (api_client v2 bóc envelope + refresh single-flight, token_storage, session_manager, device_info, biometric, member_api).
- Riverpod: `providers/` — `session` (auth+profile), `region` (khu vực đang chọn), `cart` (giỏ tách theo khu vực, persist prefs).
- Models: region, member_profile, product, cart_line, order.
- Màn: splash, login (SĐT+MK), home shell (bottom nav + region selector), catalog (tìm/thêm giỏ), product detail (bậc giá/đơn vị/tồn), cart (tạm tính + gửi đơn), orders, wallet (ví điểm), account (hồ sơ + công nợ + đăng xuất).
- `pubspec.yaml`: flutter_riverpod, http, secure_storage, local_auth, cached_network_image, photo_view, intl. **Firebase hoãn** (chờ project + service account).

**Follow-up app (slice sau):** đổi MK lần đầu + biometric lock screen; màn chi tiết đơn + hủy đơn + đặt lại; promotion/support/notification screens; FCM init; icon/splash/branding; platform folders (android/ios) qua `flutter create .`; widget/integration tests.

## 8. Việc tiếp theo (sau khi plan được approve)

1. Chốt Q1–Q7 với Arch Lead → viết ADR cho Q1/Q2 nếu cần.
2. Spec chi tiết từng endpoint `bt.member.*` (request/response, business rules, error codes) — Integration Spec.
3. Scaffold repo Flutter member app + tái dùng lớp hạ tầng saleman.
4. Implement MVP theo GĐ1, kèm test isolation ngay từ đầu.
```
Done / Next / Handoff sẽ tổng kết cuối mỗi session.
```
