import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/member_api.dart';

/// Lớp gọi API dùng chung cho mọi controller/screen.
final memberApiProvider = Provider<MemberApi>((ref) => const MemberApi());

/// Bộ đếm để buộc màn "Đơn hàng" tải lại (tăng sau khi đặt đơn thành công).
final ordersRefreshProvider = StateProvider<int>((ref) => 0);

/// Tab đang mở của HomeShell (0 Trang chủ · 1 Danh mục · 2 Giỏ hàng · 3 Đơn hàng · 4 Tài khoản).
/// Để màn PUSH bên trên shell (vd chi tiết đơn → "Đặt lại đơn") chuyển tab rồi pop về,
/// thay vì push thêm một bản sao màn hình khác chồng lên.
final homeTabProvider = StateProvider<int>((ref) => 0);

/// Yêu cầu màn Giỏ hàng tick ĐÚNG các dòng này (key `product|unit`), bỏ tick phần còn lại.
/// Dùng cho "Đặt lại đơn": giỏ có thể đang chứa SP khác, nhưng đặt lại thì chỉ đặt đơn cũ.
/// null = không có yêu cầu. Giỏ tiêu thụ xong tự đặt lại null (yêu cầu dùng 1 lần).
final cartFocusProvider = StateProvider<Set<String>?>((ref) => null);

/// Index các tab — tránh rải số ma khắp code.
class HomeTab {
  static const home = 0;
  static const catalog = 1;
  static const cart = 2;
  static const orders = 3;
  static const account = 4;
}
