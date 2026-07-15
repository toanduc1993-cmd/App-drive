# Rà soát chức năng App BTNET Member so với BRD

> Cập nhật: 2026-07-15 · Đối chiếu `BRD_App_Thanhvien_v1.0` với code hiện tại (backend `lilog/modules/btnet` + app Flutter).
> Ký hiệu: ✅ Xong · 🟡 Một phần · ❌ Thiếu (thuộc MVP) · 🔵 Giai đoạn 2 (BRD đã xếp mở rộng)

## Tổng quan
- **Nền tảng đã vững**: auth member, khu vực×nhóm, catalog+giá, giỏ+đặt hàng, theo dõi đơn, ảnh sản phẩm (MinIO), 5 màn UI theo prototype.
- **Backend đi trước app**: nhiều API đã có (`loyalty`, `finance`, `promotion`, `support`, `notification`) nhưng **app chưa có màn hình** dùng chúng.
- **Khoảng trống MVP lớn nhất**: checkout (địa chỉ/ngày giao/ghi chú), đổi mật khẩu lần đầu, MOQ/bội số, hộp thư thông báo, ví điểm, hỗ trợ/FAQ, hồ sơ tài khoản.

---

## 4.1 Đăng nhập & tài khoản (MVP)
| Mã | Yêu cầu | Trạng thái | Ghi chú |
|---|---|---|---|
| ACC-01 | Đăng nhập SĐT + mật khẩu | ✅ | |
| ACC-02 | Liên kết mã KH, chặn khi khóa | ✅ | backend `bt_member_account` |
| ACC-03 | **Bắt buộc đổi MK lần đầu** + tự đổi MK | ❌ | cột `must_change_password` có sẵn nhưng **app chưa có màn đổi MK**, chưa ép |
| ACC-04 | Quên MK qua OTP SMS | 🔵 | đã chốt hoãn GĐ2 (cần SMS brandname) |
| ACC-05 | Nhớ đăng nhập + **sinh trắc học** | 🟡 | nhớ đăng nhập ✅; `biometric_service` có sẵn nhưng **chưa gắn màn khóa vân tay** |
| ACC-06 | Hiển thị nhóm, khu vực, **hạn mức**, công nợ | 🟡 | có nhóm/khu vực/công nợ; **hạn mức tín dụng chưa hiển thị** |
| ACC-07 | **Quản lý hồ sơ**: địa chỉ giao, người liên hệ, thông tin xuất HĐ | ❌ | account chỉ xem, **chưa sửa hồ sơ/địa chỉ** |
| ACC-08 | Đăng xuất; giới hạn thiết bị/phiên | 🟡 | đăng xuất ✅; giới hạn phiên chưa |
| ACC-09 | Chọn/đổi khu vực | ✅ | |

## 4.2 Danh mục (MVP)
| Mã | Yêu cầu | Trạng thái | Ghi chú |
|---|---|---|---|
| CAT-01 | Duyệt theo ngành hàng | 🟡 | có API `categories` nhưng **app chưa có lọc/chip ngành hàng** |
| CAT-02 | Giá theo khu vực × nhóm | ✅ | |
| CAT-03 | **Tồn kho khả dụng** / trạng thái hàng | ❌ | catalog gọi `check_availability:false` → không hiện tồn |
| CAT-04 | Tìm kiếm ✅ / **lọc ngành hàng, sắp xếp** | 🟡 | tìm kiếm ✅; lọc + sắp xếp ❌ |
| CAT-05 | Nhãn Mới / Khuyến mại / Bán chạy | ❌ | chưa có badge nhãn |
| CAT-06 | Yêu thích / hay mua | 🔵 | ưu tiên Thấp |

## 4.3 Chi tiết sản phẩm & ảnh (MVP → mở rộng)
| Mã | Yêu cầu | Trạng thái | Ghi chú |
|---|---|---|---|
| PDP-01 | Mô tả, thương hiệu, ngành hàng | 🟡 | hiện tên/mã/giá/đơn vị; **mô tả/thương hiệu chưa hiển thị** |
| PDP-02 | Gallery nhiều ảnh + phóng to | ✅ | MinIO + photo_view |
| PDP-03 | **Bảng thông số** (quy cách, ĐVT, trọng lượng, xuất xứ, bảo quản) | ❌ | chưa có |
| PDP-04 | Bậc giá, KM đang áp, tồn, thêm giỏ | 🟡 | bậc giá/đơn vị ✅; KM + tồn trên PDP ❌ |
| PDP-05 | Tài liệu đính kèm (PDF, chứng nhận) | 🔵 | mở rộng |
| PDP-06 | Sản phẩm liên quan/mua kèm | 🔵 | mở rộng |

## 4.4 Giỏ hàng & đặt hàng (MVP)
| Mã | Yêu cầu | Trạng thái | Ghi chú |
|---|---|---|---|
| ORD-01 | Giỏ hàng, lưu giữa phiên | ✅ | tách theo khu vực |
| ORD-02 | **MOQ + bội số đóng gói** | ❌ | app chưa kiểm/hiển thị MOQ, bội số |
| ORD-03 | Đặt nhanh (mã/quét) + **đặt lại đơn cũ** | 🟡 | API `reorder` có sẵn nhưng **app chưa nối**; quét mã ❌ |
| ORD-04 | Đặt theo combo/gói | ❌ | backend hỗ trợ combo, app chưa surface |
| ORD-05 | Gợi ý mua kèm | 🔵 | |
| ORD-06 | **Checkout: chọn địa chỉ giao, ngày giao, ghi chú, xác nhận** | ❌ | `create_order` nhận notes/address nhưng **app chưa có màn checkout** (đặt thẳng, không chọn địa chỉ/ngày) |
| ORD-07 | Tạm tính (tiền hàng, CK, quà, điểm, thuế, tổng) | 🟡 | tổng + chiết khấu ✅; **thuế/quà/điểm chưa tách rõ** |
| ORD-08 | Tiêu điểm trừ vào đơn | 🔵 | GĐ2 |

## 4.5 Khuyến mãi & chiết khấu (MVP cơ bản → mở rộng)
| Mã | Yêu cầu | Trạng thái | Ghi chú |
|---|---|---|---|
| PRM-01 | **Hiển thị chương trình KM** áp cho khách | 🟡 | API `promotion/list` có; **app chưa có màn Khuyến mãi** (menu → "đang phát triển") |
| PRM-02 | Tự áp KM/chiết khấu | ✅ | backend `sale.promo` khi preview/tạo đơn |
| PRM-03 | Quà tặng kèm + chọn quà | 🟡 | backend áp; app chưa hiện/chọn quà |
| PRM-04 | Tiến độ tích lũy doanh số theo chương trình | ❌ | |
| PRM-05 | Mã KM / voucher | 🔵 | |
| PRM-06 | Ưu tiên/loại trừ KM | ✅ | xử lý ở ERP/sale.promo |

## 4.6 Theo dõi đơn (MVP)
| Mã | Yêu cầu | Trạng thái | Ghi chú |
|---|---|---|---|
| TRK-01 | Danh sách đơn + lọc trạng thái/thời gian | 🟡 | list + chip trạng thái ✅; **lọc theo thời gian** ❌ |
| TRK-02 | Chi tiết đơn (SP, SL, giá, KM, tổng, trạng thái) | ✅ | có timeline + dòng hàng |
| TRK-03 | Lịch giao dự kiến | 🟡 | `expected_delivery` chưa surface rõ |
| TRK-04 | Lịch sử mua + **đặt lại từ lịch sử** | 🟡 | lịch sử ✅; nút đặt lại ở chi tiết đơn ❌ |

## 4.7 Công nợ & thanh toán (MVP xem → mở rộng)
| Yêu cầu | Trạng thái | Ghi chú |
|---|---|---|
| Xem tổng công nợ | ✅ | Home + Account |
| **Chi tiết theo hóa đơn, hạn mức còn lại, khoản sắp/quá hạn** | ❌ | mới chỉ tổng công nợ, chưa có màn chi tiết công nợ |
| Thanh toán online (VNPay/Momo…) | 🔵 | GĐ2 |
| Hóa đơn điện tử | 🔵 | GĐ2 |

## 4.8 Thông báo (MVP)
| Yêu cầu | Trạng thái | Ghi chú |
|---|---|---|
| **Push FCM** (đơn duyệt/giao, KM, nhắc nợ) | ❌ | API `register_device` có; **chưa init FCM, chưa worker gửi** (chờ Firebase project) |
| **Hộp thư trong app** + đánh dấu đã đọc + bật/tắt theo loại | ❌ | API `inbox`/`mark_read` có; **app chưa có màn Thông báo** (chuông ở Home chưa nối) |

## 4.9 Báo cáo cho thành viên (Phase 2)
| Yêu cầu | Trạng thái | Ghi chú |
|---|---|---|
| Doanh số tích lũy, tiến độ thưởng, thống kê mua | 🔵 | GĐ2 (menu "Báo cáo" → "đang phát triển") |

## 4.10 Tích điểm & đổi quà (MVP tích điểm → mở rộng)
| Yêu cầu | Trạng thái | Ghi chú |
|---|---|---|
| Tích điểm tự động theo đơn | ✅ | module `loyalty` |
| **Ví điểm: số dư, lịch sử tích/tiêu, sắp hết hạn** | 🟡 | API `wallet/history` có; Home hiện số dư; **màn Ví điểm chi tiết chưa nối** (`wallet_screen` bị bỏ khỏi nav) |
| Quét QR bao bì tích điểm | 🔵 | GĐ2 |
| Đổi quà / voucher | 🔵 | GĐ2 |
| Tiêu điểm trừ đơn | 🔵 | GĐ2 |

## 4.11 Loyalty / Membership (MVP hiển thị hạng)
| Yêu cầu | Trạng thái | Ghi chú |
|---|---|---|
| **Hiển thị hạng thành viên** | 🟡 | API `tier` có; app đang hiện "Vàng" **cứng** — chưa lấy hạng thật |
| Quyền lợi & điều kiện lên/giữ hạng | 🔵 | mở rộng |

## 4.12 Hỗ trợ & liên hệ (MVP)
| Yêu cầu | Trạng thái | Ghi chú |
|---|---|---|
| **FAQ theo chủ đề** | ❌ | API `support/faq` có; **app chưa có màn Hỗ trợ** |
| **Hotline / Zalo OA / sales phụ trách** | ❌ | API `support/contacts` có; app chưa nối |

---

## Danh sách việc còn thiếu — ưu tiên MVP (nên làm trước)
1. **Checkout đầy đủ** (ORD-06): màn xác nhận đơn — chọn/ nhập địa chỉ giao, ngày giao mong muốn, ghi chú.
2. **Đổi mật khẩu lần đầu + tự đổi MK** (ACC-03) + màn đổi mật khẩu.
3. **Màn Thông báo** (§4.8) — hộp thư in-app + đánh dấu đã đọc (nối chuông Home). Push FCM chờ Firebase.
4. **Màn Hỗ trợ/FAQ + liên hệ** (§4.12) — nối `faq`/`contacts`.
5. **Màn Ví điểm** (§4.10) — số dư + lịch sử; **hạng thành viên thật** (§4.11) thay "Vàng" cứng.
6. **Màn Khuyến mãi** (PRM-01) — nối `promotion/list`.
7. **Đặt lại đơn** (ORD-03/TRK-04) — nối `reorder` (nút ở chi tiết đơn + menu Home).
8. **MOQ + bội số** (ORD-02) — kiểm tra/hiển thị khi thêm giỏ.
9. **Tồn kho + nhãn + lọc ngành hàng** (CAT-03/04/05).
10. **Thông số & mô tả sản phẩm** (PDP-01/03).
11. **Công nợ chi tiết + hạn mức** (§4.7 + ACC-06).
12. **Sinh trắc học** (ACC-05) — nối `biometric_service`.
13. **Quản lý hồ sơ/địa chỉ** (ACC-07).

## Giai đoạn 2 (BRD đã xếp mở rộng — chưa cần làm)
Quên MK OTP · Thanh toán online + HĐĐT · Đổi quà + quét QR bao bì · Tiêu điểm trừ đơn · Báo cáo doanh số/thưởng · Quyền lợi theo hạng · Combo/mua kèm/gợi ý nâng cao · Chặn/duyệt đơn vượt hạn mức.
