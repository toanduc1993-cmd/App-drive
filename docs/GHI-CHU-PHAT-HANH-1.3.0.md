# Ghi chú phát hành — ứng dụng tài xế 1.3.0 (bản dựng 21)

**Ngày soạn:** 25/12/2026.
**Trạng thái:** nhãn thử `v1.3.0-rc.1`. Đã thử trên máy ảo với cặp bản thử trong máy, **chưa thử trên lab**.
**Người quyết định:** anh Toàn (phụ trách sản phẩm XECA). Anh Toàn duyệt bản 1.3.0 ngày 25/12/2026.
**Đi cùng máy chủ:** XECA Kho vận `ycbs03.4-rc.1`. Xem ghi chú phát hành máy chủ
`docs/xeca/spec/GHI-CHU-PHAT-HANH-ycbs03.4-giao-dien-moi.md` trong kho `xecakhovan`.

| | |
|---|---|
| Nhánh | `tinh-nang/giao-dien-moi` |
| Phiên bản | 1.3.0, bản dựng 21 |
| Thay cho | 1.1.1 (bản dựng 8) đang chạy. **Không phát hành 1.1.2**: 1.1.2 đã được gộp vào 1.3.0 |

## 1. Thứ tự lên bản: máy chủ trước, ứng dụng sau

1. Lên máy chủ `ycbs03.4` trước, khai số điện thoại cho tài xế đối tác (ghi chú máy chủ, mục 3).
2. Sau khi máy chủ chạy ổn, mới phát hành ứng dụng 1.3.0.

Ứng dụng 1.1.1 vẫn chạy được với máy chủ mới; đã thử hết chặng 1. Tài xế cập nhật dần, không cần cùng lúc.

## 2. Bản này có gì

**Giao diện mới theo bản phác (23 màn).** Danh sách việc chia "Cần làm ngay"; thẻ đơn ghi mặt hàng chính, số mặt hàng, giờ ở bến.
Đếm hàng từng dòng ("Đủ" / "Thiếu"). Mã giao hàng 6 số. Màn "Xong" nói rõ việc tiếp theo. Bước 18 và 19 nằm trên một màn.

**Sửa lỗi của bản đang chạy:**
- Kho tổng chưa báo xuất, hoặc đang chờ kho sửa phiếu sau khi báo thiếu, thì ứng dụng chưa cho đếm.
- Bản đếm chỉ xoá khi máy chủ đã ghi nhận.
- Đơn có biên bản chênh lệch không bị xếp nhầm vào "Đã xong".
- Tài xế XECA đã báo tới bến thì mở lại được màn mã 6 số.

**Thêm ở bản dựng 21:**
1. **Hẹn giờ nhận ở bến.**
   - Ngày yêu cầu của đơn đã qua thì ứng dụng chọn sẵn hôm nay. Từ hôm nay trở đi thì giữ ngày yêu cầu.
   - Tài xế vẫn chọn được giờ đã qua; ứng dụng không chặn. Giờ đang chọn sớm hơn hiện tại thì hiện một dòng vàng: "Giờ này đã qua.
     Kiểm tra lại ngày và giờ."
2. **Tên bưu điện kèm xã.**
   - Tên điểm giao chặng 2 trống, hoặc đúng bằng "Bưu điện", thì ứng dụng ghép thêm xã lấy từ địa chỉ, ví dụ "Bưu điện Xã Vạn An".
     Không tách được xã thì ghép kèm địa chỉ. Tên đã đầy đủ thì giữ nguyên.
   - Áp dụng cho: thẻ đơn, chi tiết, màn giao, màn không giao được, màn "Xong" và ô tìm (tìm được theo tên xã).
   - Cùng quy tắc với tin Zalo của máy chủ.
3. **Câu chặn bước 6 mới.** Tài xế đối tác (người nhận tại bến) chưa có số điện thoại thì ứng dụng ghi: tài xế đó chưa có số, hãy
   báo vận hành đối tác khai số, rồi bấm lại. Nút "Gọi người nhận tại bến" giữ nguyên.

## 3. Bước 10 tự động

Máy chủ có thiết lập bước 10 tự động, mặc định **tắt**. Khi tắt, tài xế đối tác vẫn bấm "Bắt đầu" như bản đang chạy. Khi bật, ứng
dụng 1.3.0 tự đi tiếp; ứng dụng 1.1.1 còn bấm "Bắt đầu" thì máy chủ trả thành công, không báo lỗi.

## 4. Quay lui

- Gỡ 1.3.0 khỏi kênh phát hành, đưa lại 1.1.1. Máy Android đã cài 1.3.0 muốn về 1.1.1 thì phải gỡ ứng dụng rồi cài lại. Trước khi
  gỡ, tài xế gửi hết việc đang chờ mạng, vì gỡ ứng dụng sẽ mất các việc chưa gửi.
- 1.3.0 đã thử chạy được với máy chủ `ycbs03.2`. Nếu máy chủ hạ về bản trước, tài xế đang dùng 1.3.0 vẫn làm việc được.

## 5. Kiểm thử đã chạy (25/12/2026)

- **Kiểm thử tự động:** 124 kiểm thử, đạt cả 124. Công cụ phân tích mã không báo lỗi.
- **Trên máy ảo, với máy chủ có `ycbs03.3` và phần người nhận mới:**
  - chặng 1 đi hết vòng;
  - chặng 2: một đơn giao được và hoàn tất, một đơn không giao được;
  - hẹn giờ với ngày yêu cầu hôm qua, và chọn giờ đã qua;
  - các màn "Lịch sử", "Không có việc";
  - danh sách có hai bưu điện khác xã.

  Ảnh ở `_xem-thu/giao-dien-dot-B/SO-SANH-1.3.0.html`.

## 6. Điểm cần biết

- Địa chỉ dòng 1 đã bắt đầu bằng "Bưu điện" thì tên hiện bị lặp, ví dụ "Bưu điện Bưu điện Cửa Lò, …". Máy chủ (tin Zalo) cũng hiện
  như vậy. Giữ cùng quy tắc với máy chủ; đề xuất sửa cả hai ở bản sau.
- Không có cả tên lẫn địa chỉ thì ứng dụng ghi "Bưu điện", còn tin Zalo của máy chủ ghi "(chưa có tên)".
- Ứng dụng so tên không dấu ở ô tìm; không chuẩn hoá Unicode tổ hợp (cần thư viện mới, chưa thêm).
