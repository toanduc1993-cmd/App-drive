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
