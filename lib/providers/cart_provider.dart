import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/cart_line.dart';
import '../utils/cart_helpers.dart';

/// Giỏ hàng TÁCH THEO KHU VỰC (BRD §4.4) — `Map<regionId, lines>`. Giữ ở client,
/// lưu vào shared_preferences để không mất giữa các phiên.
class CartController extends StateNotifier<Map<int, List<CartLine>>> {
  CartController() : super(const {}) {
    _restore();
  }

  // v2: đổi key để bỏ giỏ cũ có dòng unit=0 (lỗi trước khi sửa đơn vị tính). Giỏ cũ v1 bị loại.
  static const _prefKey = 'member_cart_v2';

  /// Người dùng đã thao tác giỏ chưa — chặn _restore (async) ghi đè state sau khi user đã
  /// thêm/xóa (race lúc mở app: xóa xong bị khôi phục lại giỏ cũ).
  bool _touched = false;

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey);
    if (raw == null || _touched) return; // đã thao tác → không khôi phục đè lên
    try {
      final decoded = (jsonDecode(raw) as Map).cast<String, dynamic>();
      final restored = <int, List<CartLine>>{};
      decoded.forEach((k, v) {
        // Loại dòng đơn vị không hợp lệ (unit <= 0) — chống lỗi "sai đơn vị tính" ở preview.
        final lines = (v as List)
            .map((e) => CartLine.fromJson((e as Map).cast<String, dynamic>()))
            .where((l) => l.unit > 0)
            .toList();
        if (lines.isNotEmpty) restored[int.parse(k)] = lines;
      });
      if (!_touched) state = restored; // kiểm tra lại sau await
    } catch (_) {
      // giỏ hỏng → bỏ qua, bắt đầu giỏ rỗng
    }
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = state.map((k, v) => MapEntry(k.toString(), v.map((e) => e.toJson()).toList()));
    await prefs.setString(_prefKey, jsonEncode(encoded));
  }

  /// Xóa sạch giỏ + prefs (dùng khi đăng xuất — chống giỏ member này lộ sang member khác).
  Future<void> clearAll() async {
    _touched = true;
    state = const {};
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefKey);
  }

  List<CartLine> linesFor(int regionId) => state[regionId] ?? const [];

  int countFor(int regionId) => linesFor(regionId).fold(0, (p, l) => p + l.quantity);

  num totalFor(int regionId) => linesFor(regionId).fold(0, (p, l) => p + l.lineTotal);

  void _setRegionLines(int regionId, List<CartLine> lines) {
    _touched = true; // đánh dấu để _restore không ghi đè state vừa đổi
    state = {...state, regionId: lines};
    _persist();
  }

  /// Thêm/cộng dồn 1 dòng vào giỏ của khu vực. Bỏ qua nếu đơn vị không hợp lệ (unit <= 0).
  void addLine(int regionId, CartLine line) {
    if (line.unit <= 0) return; // sản phẩm chưa cấu hình đơn vị tính → không thêm
    final lines = [...linesFor(regionId)];
    final idx = lines.indexWhere((l) => l.product == line.product && l.unit == line.unit);
    if (idx >= 0) {
      lines[idx].quantity += line.quantity;
    } else {
      lines.add(line);
    }
    _setRegionLines(regionId, lines);
  }

  /// Đặt dòng với SỐ LƯỢNG CHỈ ĐỊNH — đã có thì GHI ĐÈ, không cộng dồn.
  /// Dùng cho "Đặt lại đơn": giỏ phải khớp đúng đơn cũ. Giỏ đang có 10 chai mà đơn cũ
  /// 2 chai thì kết quả phải là 2, không phải 12.
  void setLine(int regionId, CartLine line) {
    if (line.unit <= 0) return;
    final lines = [...linesFor(regionId)];
    final idx = lines.indexWhere((l) => l.product == line.product && l.unit == line.unit);
    if (idx >= 0) {
      lines[idx] = line;
    } else {
      lines.add(line);
    }
    _setRegionLines(regionId, lines);
  }

  void setQuantity(int regionId, int product, int unit, int quantity) {
    final lines = [...linesFor(regionId)];
    final idx = lines.indexWhere((l) => l.product == product && l.unit == unit);
    if (idx < 0) return;
    if (quantity <= 0) {
      lines.removeAt(idx);
    } else {
      lines[idx].quantity = quantity;
    }
    _setRegionLines(regionId, lines);
  }

  /// Đồng bộ giá từ kết quả `preview` của server (giá đã CHỌN BẬC theo số lượng).
  /// Server là nguồn đúng — tránh app tự tính bậc rồi lệch với lúc tạo đơn (đơn sẽ bị chặn).
  /// [previewLines] = mảng `lines` trong response preview.
  void applyPreviewPrices(int regionId, List<dynamic> previewLines) {
    if (previewLines.isEmpty) return;
    final lines = [...linesFor(regionId)];
    if (applyPreviewPricesTo(lines, previewLines)) _setRegionLines(regionId, lines);
  }

  /// Xóa đúng các dòng vừa đặt (đặt một phần giỏ) — phần còn lại giữ nguyên.
  /// Khớp theo (product, unit) chứ không theo tham chiếu: dòng có thể đã được
  /// applyPreviewPrices thay giá giữa chừng.
  void removeLines(int regionId, List<CartLine> removed) {
    if (removed.isEmpty) return;
    final keys = removed.map((l) => '${l.product}|${l.unit}').toSet();
    final lines = [...linesFor(regionId)]..removeWhere((l) => keys.contains('${l.product}|${l.unit}'));
    _setRegionLines(regionId, lines);
  }

  void removeLine(int regionId, int product, int unit) {
    final lines = [...linesFor(regionId)]..removeWhere((l) => l.product == product && l.unit == unit);
    _setRegionLines(regionId, lines);
  }

  void clear(int regionId) => _setRegionLines(regionId, const []);
}

final cartProvider = StateNotifierProvider<CartController, Map<int, List<CartLine>>>(
  (ref) => CartController(),
);
