import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/member_api.dart';

/// Lớp gọi API dùng chung cho mọi controller/screen.
final memberApiProvider = Provider<MemberApi>((ref) => const MemberApi());

/// Bộ đếm để buộc màn "Đơn hàng" tải lại (tăng sau khi đặt đơn thành công).
final ordersRefreshProvider = StateProvider<int>((ref) => 0);
