import '../models/cart_line.dart';
import '../models/product.dart';

/// Dựng CartLine từ product + đơn vị đã chọn (mặc định = đơn vị nhỏ nhất).
CartLine buildCartLine(Product p, {ProductUnit? unit, int quantity = 1}) {
  final u = unit ?? p.defaultUnit;
  return CartLine(
    product: p.id,
    code: p.code,
    name: p.name,
    price: u?.price ?? p.price,
    unit: u?.id ?? 0,
    unitName: u?.displayName ?? p.unitName,
    image: p.image,
    quantity: quantity,
  );
}
