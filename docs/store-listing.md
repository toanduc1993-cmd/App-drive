# XECA Tài xế — Thông tin khai báo App Store Connect

> Bám đúng tính năng hiện có của bản 1.0.0 (SPEC app tài xế v1). KHÔNG nêu ký tên, quét QR
> (pha 2). App B2B: chỉ đăng nhập bằng tài khoản do XECA cấp, không có đăng ký.
> Ô ghi `‹…›` là giá trị cần người phụ trách điền / xác nhận trước khi nộp.

---

## 1. App Information

| Trường | Giá trị |
|---|---|
| Name (≤ 30) | **Phương án A:** `Xeca Khovan Tài xế` (18) · **Phương án B:** `Xeca Logistic Driver` (20) |
| Subtitle (≤ 30) | A: `Giao nhận hàng cho tài xế` (25) · B: `Giao nhận Kho vận cho tài xế` (28) |
| Bundle ID | `vn.xeca.khovan.driver` |
| SKU | `XECA-KHOVAN-DRIVER` |
| Primary Language | Vietnamese |
| Primary Category | Business |
| Secondary Category | Productivity |
| Content Rights | Không chứa / hiển thị nội dung bên thứ ba → *No* |
| Age Rating | Trả lời *None / No* cho mọi câu → **4+** |
| Privacy Policy URL | `‹https://xeca.vn/chinh-sach-bao-mat›` (bắt buộc, phải truy cập công khai) |
| Copyright | `2026 ‹tên pháp nhân sở hữu XECA›` |

**Tên app:**
- A hợp với ngôn ngữ chính tiếng Việt. Người dùng tìm "xeca", "khovan", "tài xế" đều ra.
- B nghe quốc tế hơn, nhưng đúng ngữ pháp phải là "Logistic**s**". Nếu chọn B, nên dùng `Xeca Logistics Driver` (21).
- Tên trên App Store cần là duy nhất. Hãy giữ chỗ tên ngay khi tạo app.
- Tên dưới icon trên màn hình chính là `CFBundleDisplayName` (đang là `XECA Tài xế`, 11 ký tự). Tên này không bắt buộc trùng tên store. iPhone cắt bớt khi dài hơn khoảng 12 ký tự, nên giữ ngắn.

**Phân phối (quan trọng):** app chỉ dùng cho tài xế XECA và tài xế đối tác, người ngoài không đăng nhập được.
Apple hay từ chối loại này theo guideline 3.2 nếu để công khai. Nên chọn một trong hai:
- **Unlisted App** (khuyên dùng): không hiện khi tìm kiếm, chỉ cài qua link. Nộp form yêu cầu tại
  developer.apple.com/contact/request/unlisted-app sau khi tạo app trên App Store Connect;
- **Custom App** qua Apple Business Manager (nếu đối tác có ABM).

## 2. Pricing and Availability

- Price: **Free**. Không có In-App Purchase.
- Availability: **Vietnam** only.

## 3. Version 1.0.0 — nội dung hiển thị

### Promotional Text (≤ 170, đổi được không cần duyệt lại)

Nhận việc, chụp ảnh bằng chứng và bàn giao hàng ngay trên điện thoại. Vẫn thao tác được khi mất sóng — app tự đồng bộ khi có mạng trở lại.

### Description (≤ 4000)

‹Tên app› là ứng dụng dành cho tài xế trong luồng giao nhận XECA Kho vận: nhận hàng tại kho, vận chuyển tới kho trung chuyển và giao tới bưu điện. Mọi bước bàn giao được ghi lại kèm thời gian, vị trí và ảnh bằng chứng.

Lưu ý: Ứng dụng chỉ dành cho tài xế XECA và tài xế của đối tác kho trung chuyển. Bạn cần tài khoản do bộ phận vận hành XECA cấp để đăng nhập.

TÍNH NĂNG CHÍNH

• Việc của tôi
Xem danh sách việc được giao, chia theo "Đang làm" và "Đã xong". Mỗi việc hiển thị rõ chặng, điểm lấy, điểm giao, thời điểm cần có mặt và nút thao tác tiếp theo.

• Chi tiết yêu cầu
Xem danh mục hàng (mã, tên, đơn vị, số lượng, lô và hạn dùng nếu có), người liên hệ và nhật ký các bước đã làm. Bấm vào địa chỉ để mở bản đồ, bấm vào số điện thoại để gọi.

• Thao tác theo từng bước
Nhận hoặc từ chối việc, chốt lịch, nhận hàng, bàn giao, xuất kho, giao bưu điện và hoàn tất. App chỉ hiện đúng thao tác bạn được phép làm ở thời điểm đó.

• Ảnh và vị trí làm bằng chứng
Chụp ảnh lô hàng, biên bản, phiếu giao ngay trong app. Vị trí tại điểm nhận, bàn giao và giao hàng được ghi kèm thao tác để đối chiếu khi cần.

• Mã bàn giao
Hiển thị mã bàn giao 6 số để bên nhận xác nhận, tránh giao nhầm người.

• Làm việc khi mất sóng
Thao tác và ảnh được lưu trên máy khi không có mạng, tự gửi lên khi có mạng trở lại. Băng trạng thái cho biết còn bao nhiêu thao tác chờ đồng bộ.

• Thông báo việc mới
Nhận thông báo ngay khi có việc cần làm hoặc việc thay đổi.

• Nhiều tài khoản trên một máy
Chuyển nhanh giữa các tài khoản tài xế dùng chung thiết bị.

Tải ‹Tên app› để thực hiện và theo dõi việc giao nhận của bạn ngay trên điện thoại.

### Keywords (≤ 100, phân cách bằng dấu phẩy, không lặp từ trong Name)

Phương án A (`Xeca Khovan Tài xế`):
```
giao nhận,kho vận,vận chuyển,bàn giao,giao hàng,bưu điện,logistics,driver,shipper,lái xe
```

Phương án B (`Xeca Logistics Driver`), bỏ các từ đã có trong tên:
```
tài xế,giao nhận,kho vận,vận chuyển,bàn giao,giao hàng,bưu điện,shipper,lái xe,khovan
```

### URL

| Trường | Giá trị |
|---|---|
| Support URL (bắt buộc) | `‹https://xeca.vn/ho-tro›` — trang có email / hotline hỗ trợ |
| Marketing URL (tuỳ chọn) | `‹https://xeca.vn›` |

### Screenshots

- App đang khai báo `TARGETED_DEVICE_FAMILY = "1,2"` (iPhone + iPad) → **bắt buộc có ảnh iPad 13"**.
  Nếu không phục vụ iPad, đổi thành `1` (chỉ iPhone) trong Xcode trước khi archive.
- iPhone 6.9" (1320 × 2868) hoặc 6.5" (1284 × 2778), dọc, 3–10 ảnh. Thứ tự đề xuất:
  1. Việc của tôi (tab Đang làm, có vài thẻ);
  2. Chi tiết yêu cầu (danh mục hàng + nhật ký);
  3. Form thao tác có ảnh chụp;
  4. Mã bàn giao 6 số;
  5. Băng "chờ đồng bộ" khi mất mạng.
- Chụp trên bản PROD / dữ liệu demo, **không** để lộ badge môi trường LAB/STAGING hay dữ liệu khách thật.

## 4. App Review Information

| Trường | Giá trị |
|---|---|
| Sign-in required | Yes |
| Username | `‹tài khoản demo trên PROD, vd reviewer.apple›` |
| Password | `‹…›` |
| Contact | `‹họ tên, SĐT, email người phụ trách›` |

Bản release luôn trỏ PROD (`khovan.xeca.vn`), nên tài khoản demo phải nằm trên PROD, có role tài xế,
có sẵn ít nhất 1 việc "Đang làm" có nút thao tác và vài việc "Đã xong". Giữ tài khoản sống suốt thời gian duyệt.

**Notes (dán nguyên văn, tiếng Anh):**

```
‹App name› is an internal logistics app for drivers of XECA and its partner
warehouses. Accounts are issued by XECA operations; there is no public sign-up,
so account deletion is handled by XECA operations on request.

Demo account above is a driver with sample jobs:
- "Đang làm" (In progress) tab lists assigned jobs; open one to see items,
  contacts and the step log.
- The bottom button performs the next step (e.g. accept job, pick up goods).
  Some steps ask for a photo (camera) and record the current location.
- Location is used only while the app is in use, at the moment the driver
  confirms a pick-up / hand-over / delivery step.
- Push notifications inform the driver of new jobs.
The app works offline: actions are queued and synced when the network returns.
```

## 5. App Privacy (Data Collection)

Không tracking, không quảng cáo, không SDK analytics (chỉ Firebase Messaging để nhận thông báo).

| Loại dữ liệu (Apple) | Thu thập | Linked to user | Tracking | Mục đích |
|---|---|---|---|---|
| Location → **Precise Location** | Yes | Yes | No | App Functionality |
| User Content → **Photos or Videos** | Yes | Yes | No | App Functionality |
| User Content → **Other User Content** (ghi chú, số lượng nhập ở form) | Yes | Yes | No | App Functionality |
| Identifiers → **User ID** (tên đăng nhập) | Yes | Yes | No | App Functionality |
| Identifiers → **Device ID** (mã thiết bị cho phiên đăng nhập, FCM token) | Yes | Yes | No | App Functionality |

Không thu thập: Contact Info, Health, Financial, Contacts, Browsing/Search History, Purchases, Usage Data, Diagnostics.

Quyền iOS đang khai báo trong `Info.plist` (khớp với bảng trên):
- `NSCameraUsageDescription` — chụp ảnh lô hàng, biên bản, phiếu giao;
- `NSLocationWhenInUseUsageDescription` — vị trí tại điểm nhận, bàn giao, giao hàng (không dùng vị trí nền);
- `UIBackgroundModes: remote-notification` — thông báo đẩy.

## 6. Export Compliance

App chỉ dùng HTTPS chuẩn của hệ điều hành → **exempt**. Trả lời "None of the algorithms mentioned above"
/ không dùng mã hoá riêng. Để khỏi hỏi lại mỗi build, thêm vào `Info.plist`:

```xml
<key>ITSAppUsesNonExemptEncryption</key>
<false/>
```

## 7. Kiểm tra trước khi archive

- [ ] `version:` trong `pubspec.yaml` (1.0.0+N), tăng build number mỗi lần upload.
- [ ] `env/prod.json` có Firebase project **production** + `GoogleService-Info.plist` của project đó.
- [ ] APNs Auth Key (.p8) đã tải lên Firebase project production.
- [ ] Capability Push Notifications bật trong Xcode; `aps-environment` trong `Runner.entitlements` là
      `development` — profile App Store sẽ ký thành `production`, kiểm tra lại sau khi archive.
- [ ] Quyết định iPhone-only hay iPhone + iPad (mục Screenshots).
- [ ] Trang Privacy Policy và Support đã public.
- [ ] Tài khoản demo trên PROD có dữ liệu mẫu.

---

## Phụ lục — Google Play (dùng lại mô tả mục 3)

**Short description (≤ 80):** Nhận việc, chụp ảnh và bàn giao hàng cho tài xế XECA Kho vận.
