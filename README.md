# XECA Tài xế

App Flutter cho tài xế trong luồng giao nhận **XECA Kho vận** (BTCOM → Kho Sao Nghệ → bưu điện). Tài xế XECA và tài xế Sao Nghệ dùng chung một app, thấy việc theo vai trò được gán.

- **Backend:** XECA Kho vận (`xeca-khovan`), API **v2** (`/api/v2`, envelope `{data, error, meta}`): `kv.request.me`, `my_jobs`, `detail`, `act`, `/upload`.
- **Spec:** `xeca-khovan/docs/xeca/spec/SPEC-xeca-driver-app-v1.md`.
- **Nguồn:** clone từ `btnet-member-app` (remote `upstream`), giữ phần nền (API client v2, lưu token an toàn, cấu hình môi trường, theme).

| | |
|---|---|
| Android applicationId / iOS bundle id | `vn.xeca.khovan.driver` |
| Tên app | XECA Tài xế |
| Phiên bản | `version:` trong `pubspec.yaml` |

## Môi trường

Mỗi môi trường có một file cấu hình **`env/<env>.json`**, chứa URL backend và các giá trị Firebase. Các file này **không commit**; mẫu ở `env/example.json`. Script và VS Code tự chọn đúng entrypoint và đúng file:

| Môi trường | Entrypoint | File cấu hình |
|---|---|---|
| `lab` | `lib/main_dev.dart` | `env/lab.json` |
| `staging` | `lib/main_staging.dart` | `env/staging.json` |
| `prod` | `lib/main.dart` (release luôn là PROD) | `env/prod.json` |

**Tạo file env lần đầu** (hoặc khi đổi Firebase project):
```bash
cp env/example.json env/lab.json          # sửa DEV_BASE_URL = IP máy chạy XECA nếu dùng máy thật
dart run tool/firebase_env.dart lab ~/Downloads/google-services.json [~/Downloads/GoogleService-Info.plist]
```
- Tool điền `FIREBASE_*` và giữ nguyên các khoá khác, như URL backend.
- LAB và STAGING dùng Firebase project test; PROD dùng project production riêng.

**Chạy / build:**
```bash
scripts/run.sh lab                        # flutter run (thêm -d <device> nếu nhiều máy)
scripts/build.sh lab                      # apk debug
scripts/build.sh staging apk --release
scripts/build.sh prod appbundle           # prod mặc định --release
flutter test && flutter analyze
```
- **VS Code:** chọn cấu hình "XECA Tài xế — LAB / STAGING / PROD" ở Run and Debug (`.vscode/launch.json`).
- **Bản debug:** vẫn đổi được backend trong app. Riêng Firebase project thì cố định theo file env lúc build.

## Tài khoản tài xế (cấu hình trên web XECA)

1. User **không phải admin**, gán **đúng một** role tài xế. Hai role này được module `xeca-khovan` tự tạo khi khởi động:
   - **"XECA - Tài xế XECA"**: chặng Hà Nội, bước 6–8;
   - **"XECA - Tài xế Sao Nghệ"**: bến, xe khách, kho, giao bưu điện; bước 4, 9–11, 17–19.

   Vận hành chỉ chọn được đúng loại khi gán việc. Tài xế cũng chỉ thao tác được bước thuộc loại của mình.
2. Party của user phải có trong **Vận chuyển → Cài đặt → Lái xe** (`tp.driver`). Đây là danh sách vận hành dùng để gán việc.
3. Đăng nhập app bằng username/mật khẩu đó. Tài khoản chưa có vai trò tài xế sẽ bị từ chối ngay ở màn đăng nhập.

## Thông báo đẩy (FCM)

App nhận thông báo "Cần làm: …" khi có việc cho tài xế (SPEC app §4.7, SPEC XECA §6.1). Thiếu cấu hình thì push tự tắt, app vẫn chạy.

**1. Firebase project** (người quản trị làm một lần):
- Tạo project trên Firebase console, thêm app **Android** với package `vn.xeca.khovan.driver`, thêm app **iOS** với bundle id của app.
- **iOS:**
  - tải APNs Auth Key lên Firebase (Project settings → Cloud Messaging);
  - trong Xcode, bật **Push Notifications** ở Signing & Capabilities (`Info.plist` đã có `remote-notification`).
- **Không commit** `google-services.json` / `GoogleService-Info.plist`. App khởi tạo Firebase bằng các giá trị ở bước 2.

**2. App:** `dart run tool/firebase_env.dart <env> google-services.json [GoogleService-Info.plist]` rồi `scripts/build.sh <env>` (mục Môi trường).

**3. Server XECA:**
- Tạo bảng `kv_device`: `node scripts/setup.js db --dryrun -M xeca-khovan` (xem trước), rồi `node scripts/setup.js db --sync -m kv.device`.
- Vào System → Service Providers, mở bản ghi **`xeca-fcm`** và đặt `mode: "fcm"`, `service_account: <nội dung JSON service account>`. Tải JSON này ở Project settings → Service accounts → Generate new private key.
- Bấm **Test** để kiểm tra.

**Hành vi:**
- **Đăng ký:** sau khi đăng nhập, app xin quyền thông báo và đăng ký token cho **mọi tài khoản đã lưu**.
- **Gỡ:** gỡ tài khoản hoặc đăng xuất thì gỡ token của tài khoản đó.
- **Bấm thông báo:**
  - mở chi tiết yêu cầu;
  - thông báo dành cho tài khoản khác đã lưu thì chuyển sang tài khoản đó trước;
  - app đang mở thì hiện thanh báo có nút "Xem".

## Phạm vi v1 và việc để pha 2

- **Có:** Việc của tôi (Đang làm / Đã xong), chi tiết yêu cầu, và form cho mọi bước của tài xế: b4, b6–b11 (chặng 1); b17–b19 (chặng 2).
  - Chụp ảnh bằng camera, upload ngay khi chụp.
  - Lấy GPS.
  - Mã bàn giao 6 số.
  - Mỗi lần mở form sinh một `op_id` để gửi lại không bị ghi đôi.
  - Hiện đúng lý do khi server từ chối.
- **Mạng yếu / ngoại tuyến (SPEC §4.8, URD 8.1):**
  - băng vàng / đỏ cuối màn hình, kèm số thao tác chờ;
  - "Việc của tôi" và chi tiết các việc đang làm được lưu sẵn theo từng tài khoản;
  - mọi thao tác ghi vào hàng đợi rồi đồng bộ theo thứ tự, thử lại mỗi 15 giây; ảnh chờ lưu trong thư mục riêng của app;
  - làm tiếp được khi ngoại tuyến (vd b9 → b10 → b11);
  - mã bàn giao b8 do app sinh, nên hai bên cùng mất mạng tại bến vẫn bàn giao được;
  - thao tác bị server từ chối khi đồng bộ hiện ở "Việc của tôi", kèm lý do.
  - **Thử:** bật chế độ máy bay, làm 1–2 bước, rồi tắt chế độ máy bay. Băng chuyển xanh "Đang đồng bộ" và mất khi xong.
- **Pha 2:**
  - nhắc lại thông báo 5/15 phút và "đã xem" (ADR XK-0005 mục 4);
  - ký tên trên màn hình;
  - kiểm tra và buộc cập nhật phiên bản (`VersionGate` của app gốc gọi API BTNET, cần làm API tương ứng bên XECA);
  - icon và bộ nhận diện XECA (đang dùng tạm icon cũ và logo chữ "XC").
