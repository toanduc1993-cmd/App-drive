# Ghi chú phát hành — ứng dụng tài xế 1.3.0 (bản dựng 22)

**Ngày soạn:** 25/12/2026.
**Trạng thái:** nhãn thử `v1.3.0-rc.2` (thay `v1.3.0-rc.1`, nhãn rc.1 giữ nguyên). Đã thử trên máy ảo Android với cặp bản thử
trong máy, **chưa thử trên lab**, **chưa thử iPhone** (máy dựng không có Xcode).
**Người quyết định:** anh Toàn (phụ trách sản phẩm XECA). Anh Toàn duyệt bản 1.3.0 ngày 25/12/2026.
**Đi cùng máy chủ:** XECA Kho vận `ycbs03.4-rc.2`. Xem ghi chú phát hành máy chủ
`docs/xeca/spec/GHI-CHU-PHAT-HANH-ycbs03.4-giao-dien-moi.md` trong kho `xecakhovan`.

| | |
|---|---|
| Nhánh | `tinh-nang/giao-dien-moi` |
| Phiên bản | 1.3.0, bản dựng 22 |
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

**Thêm ở bản dựng 22** (khối lệnh rc.2 của anh Toàn, 25/12/2026):

1. **Chỗ tài xế hay kẹt.**
   - Chạm ra ngoài ô nhập hoặc kéo màn thì bàn phím ẩn. Ô mã 6 số gõ đủ thì tự ẩn bàn phím. Trên iPhone, ô số có thanh "Xong".
     Ô đang gõ luôn nằm trên bàn phím.
   - Giao bưu điện chưa có vị trí: bấm nút thì ứng dụng lấy lại vị trí ngay, nút hiện "Đang lấy vị trí…". Vẫn không được thì hiện
     khung Vì sao / Bạn làm gì, có nút "Mở cài đặt định vị". Tắt định vị và bị từ chối quyền là hai câu khác nhau. Máy chủ vẫn bắt
     buộc vị trí như cũ. Tài xế từ chối quyền một lần thì ứng dụng không hỏi lại ngay; chỉ hỏi lại khi tài xế bấm nút gửi.
   - Máy ảnh bị từ chối quyền: hiện khung "Ứng dụng chưa được dùng máy ảnh" có nút "Mở cài đặt". Tài xế tự huỷ chụp thì không báo.
   - Màn đếm và màn Ghi hàng thiếu có ảnh nhỏ, bấm xem to, nút × để xoá. Mỗi thao tác tối đa 10 ảnh; đủ 10 thì báo ngay khi bấm chụp.
   - Đã nhập mà bấm quay lại thì hỏi "Bỏ phần đã nhập?".
2. **Bấm nhầm, tưởng nút hỏng.** Bấm nút là hiện vòng quay và khoá nút tới khi xong; bấm nhiều lần chỉ gửi một thao tác. Màn đếm bỏ
   qua lần chạm trong 0,5 giây sau khi bấm "Đủ". Khoá màn dọc. Chữ hệ thống phóng to tối đa 1,3 lần.
3. **Câu chữ.** Màn hẹn giờ ghi "Cần đổi giờ thì gọi điều phối.". Tên nút nhắc trong câu lỗi trùng với nút đang có trên màn. Địa chỉ đã
   bắt đầu bằng "Bưu điện" thì dùng luôn phần tên đó ("Bưu điện Cửa Lò"), không lặp "Bưu điện Bưu điện".
4. **Bỏ phần thừa** (chỉ bỏ phần hiển thị, máy chủ vẫn lưu đủ dữ liệu):
   - Chi tiết đơn: bỏ thanh tiến độ, thẻ "Sau đó bạn làm N việc", dòng "Tự cập nhật lúc…". Khối lượng và số mặt hàng gộp một dòng.
     Đã lấy hàng thì chỉ hiện nơi giao. Ảnh đã chụp chỉ hiện khi tài xế xong phần việc.
   - Việc của tôi: nhiều việc mới gộp một băng "N việc mới chờ bạn nhận". Thẻ đơn ghi "Đơn 00513". Ô tìm chỉ hiện khi có từ 6 đơn.
   - Các màn việc: bỏ dòng "Đã có tờ khai điện tử", khung "Đếm xong thì làm tiếp", câu nộp liên phiếu dưới nút giao, bộ đếm 0/50.
     Màn đọc mã chỉ còn mã 6 số và một câu.
   - Mất mạng chỉ còn một dải; dải dưới chỉ hiện khi có việc chờ gửi. Bản chính thức ẩn dòng "Máy chủ" ở màn Tài khoản.
   - Giữ nguyên: tờ khai điện tử, số lô và hạn dùng, nút gọi, chỉ đường, "Đơn đã xong", ô "Bưu điện không ký phiếu", dòng "Chưa chụp
     được phiếu? Lưu phần đã giao, chụp sau", các thông báo việc chưa gửi hoặc bị từ chối.
5. **Màn nhỏ, chữ to.** Ở màn 360x640 với chữ 1,3 lần: tiêu đề tự thu nhỏ cho đủ chữ, nút chụp ảnh và nút ở đáy không tràn khung.

## 3. Bước 10 tự động

Máy chủ có thiết lập bước 10 tự động, mặc định **tắt**. Khi tắt, tài xế đối tác vẫn bấm "Bắt đầu" như bản đang chạy. Khi bật, ứng
dụng 1.3.0 tự đi tiếp; ứng dụng 1.1.1 còn bấm "Bắt đầu" thì máy chủ trả thành công, không báo lỗi.

## 4. Quay lui

- Gỡ 1.3.0 khỏi kênh phát hành, đưa lại 1.1.1. Máy Android đã cài 1.3.0 muốn về 1.1.1 thì phải gỡ ứng dụng rồi cài lại. Trước khi
  gỡ, tài xế gửi hết việc đang chờ mạng, vì gỡ ứng dụng sẽ mất các việc chưa gửi.
- 1.3.0 đã thử chạy được với máy chủ `ycbs03.2`. Nếu máy chủ hạ về bản trước, tài xế đang dùng 1.3.0 vẫn làm việc được.

## 5. Kiểm thử đã chạy (25/12/2026)

**Bản dựng 22:**
- **Kiểm thử tự động:** 214 kiểm thử, đạt cả 214. Công cụ phân tích mã không báo lỗi. Mỗi nhóm A, B, C, D, E một commit, kiểm thử riêng.
- **Trên máy ảo Android bật bàn phím đầy đủ trên màn hình, với máy chủ `ycbs03.4-rc.2`:**
  - chặng 1 đi hết vòng; chặng 2 giao được và hoàn tất;
  - màn 360x640, chữ 1,3 lần, bàn phím đang mở: các màn có nút chính đều bấm được sau khi ẩn bàn phím, không tràn khung;
  - tắt định vị rồi bật lại giữa chừng; từ chối quyền vị trí rồi cấp lại; từ chối quyền máy ảnh rồi cấp lại; mạng chậm; chụp 11 ảnh.
- **Chưa thử:** iPhone (máy dựng không có Xcode; thanh "Xong" trên iPhone chỉ có kiểm thử tự động). Màn "không nhận hàng" ở bến
  không đi tới được trên máy ảo vì máy chủ không mở thao tác này trong lượt thử; đã có kiểm thử tự động.
- Ảnh trước và sau từng màn ở `_xem-thu/giao-dien-dot-B/SO-SANH-1.3.0.html`, phần đầu trang.

**Bản dựng 21:**
- **Kiểm thử tự động:** 124 kiểm thử, đạt cả 124. Công cụ phân tích mã không báo lỗi.
- **Trên máy ảo, với máy chủ có `ycbs03.3` và phần người nhận mới:**
  - chặng 1 đi hết vòng;
  - chặng 2: một đơn giao được và hoàn tất, một đơn không giao được;
  - hẹn giờ với ngày yêu cầu hôm qua, và chọn giờ đã qua;
  - các màn "Lịch sử", "Không có việc";
  - danh sách có hai bưu điện khác xã.

  Ảnh ở `_xem-thu/giao-dien-dot-B/SO-SANH-1.3.0.html`.

## 6. Điểm cần biết

- Tên bưu điện bị lặp ("Bưu điện Bưu điện Cửa Lò") đã sửa ở bản dựng 22, cả ứng dụng và máy chủ (`ycbs03.4-rc.2`).
- Màn nhỏ: dải "LAB" ở đáy che một phần nút. Dải này chỉ có ở bản lab, bản chính thức không có.
- Không có cả tên lẫn địa chỉ thì ứng dụng ghi "Bưu điện", còn tin Zalo của máy chủ ghi "(chưa có tên)".
- Ứng dụng so tên không dấu ở ô tìm; không chuẩn hoá Unicode tổ hợp (cần thư viện mới, chưa thêm).
