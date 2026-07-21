import '../models/cart_line.dart';
import '../models/product.dart';

/// Dựng CartLine từ product + đơn vị đã chọn (mặc định = đơn vị nhỏ nhất).
CartLine buildCartLine(Product p, {ProductUnit? unit, int quantity = 1}) {
  final u = unit ?? p.defaultUnit;
  // SP chỉ cấu hình bậc thang (giá cơ sở = 0) → lấy giá bậc đầu để giỏ không hiện 0 ₫.
  // Giá cuối vẫn do server chốt qua preview (applyPreviewPrices).
  final unitPrice = u?.price ?? p.price;
  return CartLine(
    product: p.id,
    code: p.code,
    name: p.name,
    price: unitPrice > 0 ? unitPrice : p.displayPrice,
    unit: u?.id ?? 0,
    unitName: u?.displayName ?? p.unitName,
    image: p.listImage, // giỏ chỉ hiện ô 40–70px → dùng thumbnail cho nhẹ
    quantity: quantity,
  );
}

/// Áp giá từ kết quả `preview` của server (giá ĐÃ CHỌN BẬC theo số lượng) lên [lines].
/// Server là nguồn đúng — app tự tính bậc sẽ lệch lúc tạo đơn (đơn bị chặn).
/// Dùng chung cho giỏ (theo khu vực) và luồng "Mua ngay" (dòng rời, chưa vào giỏ).
/// [previewLines] = mảng `lines` trong response preview. → true nếu có dòng đổi giá.
bool applyPreviewPricesTo(List<CartLine> lines, List<dynamic> previewLines) {
  var changed = false;
  for (final raw in previewLines) {
    if (raw is! Map) continue;
    final m = raw.cast<String, dynamic>();
    final product = (m['product'] as num?)?.toInt();
    final unit = (m['unit'] as num?)?.toInt();
    final price = m['price'] as num?;
    if (product == null || unit == null || price == null) continue;
    final idx = lines.indexWhere((l) => l.product == product && l.unit == unit);
    if (idx >= 0 && lines[idx].price != price) {
      lines[idx].price = price;
      changed = true;
    }
  }
  return changed;
}
