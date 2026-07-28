# BTNET Member

Ứng dụng đặt hàng (Flutter) cho thành viên/khách hàng của hệ thống phân phối BTNET.
Backend là dự án **lilog** (`bt.member.*`), API v2 (`/api/v2`, envelope `{data, error, meta}`).

| | |
|---|---|
| Android applicationId | `vn.btnet.member` |
| iOS bundle id | `vn.btnet.member` |
| Phiên bản | xem `version:` trong `pubspec.yaml` (dạng `x.y.z+build`) |

---

## 1. Yêu cầu

- **Flutter** (kênh stable) + Dart — `flutter doctor` không báo lỗi chặn.
- **Android**: Android SDK (build-tools, platform-tools). Build được trên Linux/macOS/Windows.
- **iOS**: **bắt buộc macOS** + Xcode + tài khoản Apple Developer (để ký). Không build iOS trên Linux/Windows.

Cài phụ thuộc: `flutter pub get`

---

## 2. Môi trường (backend)

App chọn backend theo **entry-point** hoặc lựa chọn lúc chạy:

| Môi trường | Entry point | Backend |
|---|---|---|
| **PROD** | `lib/main.dart` (mặc định) | `https://app.liberico.vn/api/v2` |
| **LAB / DEV** | `lib/main_dev.dart` | `http://lilog1.lab.liberico.com.vn/api/v2` |
| **STAGING** | đổi trong app (bản debug) hoặc `AppConfig` | `https://lilog-test.ipcoms.com.vn/api/v2` |

- **Bản release mặc định luôn là PROD** (khoá cứng, không cho lọt LAB).
- LAB có thể trỏ host khác lúc build: `--dart-define=DEV_BASE_URL=http://172.16.9.97:3407/api/v2`.
- Bản **không phải PROD** hiện dải nhãn môi trường + host ở đáy màn (để không test nhầm).

---

## 3. Chạy dev

```bash
# LAB (backend lab)
flutter run -t lib/main_dev.dart

# LAB trỏ IP khác
flutter run -t lib/main_dev.dart --dart-define=DEV_BASE_URL=http://172.16.9.97:3407/api/v2
```

> Emulator Android là **x86_64**, máy thật thường **arm64** — `flutter run` tự chọn đúng ABI.

---

## 4. Build Android

### 4.1. APK debug (cài nhanh để test)

```bash
# Cho MÁY THẬT (arm64) — LAB
flutter build apk --debug -t lib/main_dev.dart

# Cho EMULATOR (x86_64) — nếu không thêm cờ này sẽ lỗi "libflutter.so is for EM_AARCH64"
flutter build apk --debug --target-platform android-x64 -t lib/main_dev.dart
```
File: `build/app/outputs/flutter-apk/app-debug.apk`

### 4.2. Cấu hình ký release (làm 1 lần)

Play Store **từ chối** bản ký bằng debug key. Cần tạo **upload key** (dù đã bật Play App Signing — Google chỉ ký lại ở bước cuối, artifact upload vẫn phải ký release).

**Bước 1** — tạo keystore (KHÔNG commit, tự sao lưu):
```bash
keytool -genkey -v -keystore ~/btnet-upload-keystore.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

**Bước 2** — tạo `android/key.properties` (đã được `.gitignore`):
```properties
storePassword=<mật_khẩu_keystore>
keyPassword=<mật_khẩu_key>
keyAlias=upload
storeFile=/home/quantv/btnet-upload-keystore.jks
```

> `android/app/build.gradle.kts` tự đọc file này để ký release. Không có file → tự fallback debug
> (chỉ để build chạy, KHÔNG dùng phát hành). `key.properties`, `*.jks`, `*.keystore` đã bị gitignore.

### 4.3. Build phát hành

```bash
# AAB — ĐỊNH DẠNG UPLOAD LÊN PLAY STORE (mặc định main.dart → PROD)
flutter build appbundle --release
# → build/app/outputs/bundle/release/app-release.aab

# APK release (chỉ để cài tay / phát nội bộ, KHÔNG dùng cho Play)
flutter build apk --release
```

Kiểm tra bản AAB đã ký release (không phải debug):
```bash
~/Android/Sdk/build-tools/<ver>/apksigner verify --print-certs app-release.aab 2>/dev/null | head
# hoặc kiểm keystore: keytool -list -keystore ~/btnet-upload-keystore.jks -alias upload
```

---

## 5. Build iOS (chỉ trên macOS)

```bash
flutter build ipa --release            # PROD
flutter build ipa -t lib/main_dev.dart # LAB (để test)
```
- Mở `ios/Runner.xcworkspace` bằng Xcode → **Signing & Capabilities** → chọn **Team** (Apple Developer) cho bundle id `vn.btnet.member`.
- File `.ipa`: `build/ios/ipa/`. Upload qua **Transporter** hoặc Xcode Organizer.
- Đã khai sẵn trong `Info.plist`: ATS ngoại lệ HTTP cho host LAB, `NSFaceIDUsageDescription` (mở khoá sinh trắc học), `LSApplicationQueriesSchemes: tel` (gọi hotline).
- **Push (FCM/APNs) chưa bật** — khi làm sẽ thêm capability + `GoogleService-Info.plist` sau.

---

## 6. Tăng phiên bản

Sửa `version:` trong `pubspec.yaml` — dạng `tên+build`, ví dụ `0.2.0+10`:
- `versionName` = phần trước `+` (người dùng thấy).
- `versionCode`/build = phần sau `+` — **mỗi lần upload lên Play PHẢI tăng**, nếu không Play từ chối.

---

## 7. Lưu ý

- Cài bản **release** đè bản **debug** sẽ lỗi (khác chữ ký) → gỡ bản debug trước: `adb uninstall vn.btnet.member`.
- **Sao lưu** keystore + mật khẩu ở nơi an toàn. Có Play App Signing thì mất upload key Google reset được, nhưng vẫn nên giữ.
- Bản phát hành store phải là entry `lib/main.dart` (PROD). **Không** dùng `main_dev` cho store.
- Quyền/khai báo nền tảng (INTERNET, cleartext HTTP cho LAB, biometric, url_launcher) đã cấu hình trong
  `android/app/src/main/AndroidManifest.xml` + `res/xml/network_security_config.xml` và `ios/Runner/Info.plist`.
