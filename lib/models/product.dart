/// Đơn vị tính + giá theo bậc (từ sale.price.products).
class ProductUnit {
  final int id;
  final String displayName;
  final num price;
  final num factor;

  const ProductUnit({required this.id, required this.displayName, required this.price, required this.factor});

  factory ProductUnit.fromJson(Map<String, dynamic> j) => ProductUnit(
        id: (j['id'] as num).toInt(),
        displayName: (j['display_name'] ?? j['name'] ?? '').toString(),
        price: (j['price'] as num?) ?? 0,
        factor: (j['factor'] as num?) ?? 1,
      );
}

/// Sản phẩm hiển thị trong catalog. Giữ map thô để linh hoạt với response BE.
class Product {
  final int id;
  final String code;
  final String name;
  final String? image;
  final num price;
  final String unitName;
  final num instock;
  final List<ProductUnit> units;
  // PDP-01/03 — thông số & mô tả
  final String description;
  final num? weight;
  final String origin;
  final String manufacturerCode;
  final String barcode;

  const Product({
    required this.id,
    required this.code,
    required this.name,
    this.image,
    this.price = 0,
    this.unitName = '',
    this.instock = 0,
    this.units = const [],
    this.description = '',
    this.weight,
    this.origin = '',
    this.manufacturerCode = '',
    this.barcode = '',
  });

  factory Product.fromJson(Map<String, dynamic> j) {
    final price = (j['price'] as num?) ?? (j['list_price'] as num?) ?? 0;
    final unitName = (j['unit_name'] ?? j['uom_display_name'] ?? '').toString();
    var units = ((j['units'] as List?) ?? const [])
        .map((e) => ProductUnit.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    // sale.price.products KHÔNG trả mảng `units` — chỉ có default_uom + unit_name.
    // Dựng 1 đơn vị mặc định từ default_uom để giỏ/preview gửi đúng `unit` (không phải 0).
    if (units.isEmpty && j['default_uom'] != null) {
      units = [
        ProductUnit(
          id: (j['default_uom'] as num).toInt(),
          displayName: unitName,
          price: price,
          factor: (j['unit_factor'] as num?) ?? 1,
        ),
      ];
    }
    return Product(
      id: (j['id'] as num).toInt(),
      code: (j['code'] ?? '').toString(),
      name: (j['name'] ?? j['display_name'] ?? '').toString(),
      image: j['image']?.toString(),
      price: price,
      unitName: unitName,
      instock: (j['instock'] as num?) ?? 0,
      units: units,
      description: (j['description'] ?? '').toString(),
      weight: j['weight'] as num?,
      origin: (j['origin'] ?? '').toString(),
      manufacturerCode: (j['manufacturer_code'] ?? '').toString(),
      barcode: (j['barcode'] ?? '').toString(),
    );
  }

  bool get inStock => instock > 0;

  /// Đơn vị mặc định (nhỏ nhất) để thêm vào giỏ.
  ProductUnit? get defaultUnit => units.isNotEmpty ? units.first : null;
}
