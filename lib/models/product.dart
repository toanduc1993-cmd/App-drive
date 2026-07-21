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

/// Một bậc giá theo số lượng (sale_price_tier).
/// [minQty]/[price] theo ĐVCB; [minQtyUnit]/[priceUnit]/[unitName] theo ĐƠN VỊ ĐÃ CẤU HÌNH
/// trong bảng giá (vd "Thùng (10)") — UI hiển thị theo đơn vị này cho đúng ý người cấu hình.
class PriceTier {
  final num minQty;
  final num? price;
  final num minQtyUnit;
  final num? priceUnit;
  final String unitName;

  const PriceTier({
    required this.minQty,
    this.price,
    num? minQtyUnit,
    this.priceUnit,
    this.unitName = '',
  }) : minQtyUnit = minQtyUnit ?? minQty;

  factory PriceTier.fromJson(Map<String, dynamic> j) {
    final minQty = (j['min_qty'] as num?) ?? 0;
    final price = j['price'] as num?;
    return PriceTier(
      minQty: minQty,
      price: price,
      minQtyUnit: (j['min_qty_unit'] as num?) ?? minQty,
      priceUnit: (j['price_unit'] as num?) ?? price,
      unitName: (j['unit_name'] ?? '').toString(),
    );
  }
}

/// Một thành phần trong combo (product_combo).
class ComboItem {
  final int productId;
  final String code;
  final String name;
  final num quantity; // theo đơn vị cơ bản
  final num? qtyUnit; // theo đơn vị hiển thị (nếu có)
  final String unitName;

  const ComboItem({
    required this.productId,
    this.code = '',
    this.name = '',
    this.quantity = 0,
    this.qtyUnit,
    this.unitName = '',
  });

  factory ComboItem.fromJson(Map<String, dynamic> j) => ComboItem(
        productId: (j['product_id'] as num?)?.toInt() ?? 0,
        code: (j['code'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        quantity: (j['quantity'] as num?) ?? 0,
        qtyUnit: j['qty_unit'] as num?,
        unitName: (j['unit_name'] ?? '').toString(),
      );

  /// Số lượng hiển thị: ưu tiên theo ĐVT (vd "5 Thùng (24)"), fallback ĐVCB.
  String get qtyText {
    final q = qtyUnit ?? quantity;
    final s = q == q.roundToDouble() ? q.toInt().toString() : q.toString();
    return unitName.isEmpty ? s : '$s $unitName';
  }
}

/// Sản phẩm hiển thị trong catalog. Giữ map thô để linh hoạt với response BE.
class Product {
  final int id;
  final String code;
  final String name;
  final String? image;
  /// Ảnh thu nhỏ 400px cho danh sách. Null với ảnh cũ → dùng [image].
  final String? thumbImage;
  final num price;
  final String unitName;
  final num instock;
  final bool isCombo;
  final List<ProductUnit> units;
  final List<PriceTier> tiers;
  final List<ComboItem> comboItems;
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
    this.thumbImage,
    this.price = 0,
    this.unitName = '',
    this.instock = 0,
    this.isCombo = false,
    this.units = const [],
    this.tiers = const [],
    this.comboItems = const [],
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
      thumbImage: j['thumb_image']?.toString(),
      price: price,
      unitName: unitName,
      instock: (j['instock'] as num?) ?? 0,
      isCombo: j['is_combo'] == true,
      units: units,
      tiers: ((j['tiers'] as List?) ?? const [])
          .map((e) => PriceTier.fromJson((e as Map).cast<String, dynamic>()))
          .where((t) => t.price != null) // bỏ bậc chưa đặt giá
          .toList(),
      comboItems: ((j['combo_items'] as List?) ?? const [])
          .map((e) => ComboItem.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      description: (j['description'] ?? '').toString(),
      weight: j['weight'] as num?,
      origin: (j['origin'] ?? '').toString(),
      manufacturerCode: (j['manufacturer_code'] ?? '').toString(),
      barcode: (j['barcode'] ?? '').toString(),
    );
  }

  bool get inStock => instock > 0;

  /// Ảnh cho DANH SÁCH: ưu tiên thumbnail 400px, ảnh cũ chưa có thumb thì dùng ảnh gốc.
  /// (Chi tiết SP/gallery vẫn dùng [image] để zoom nét.)
  String? get listImage => (thumbImage != null && thumbImage!.isNotEmpty) ? thumbImage : image;

  /// Chỉ hiện bảng bậc giá khi có từ 2 bậc trở lên (1 bậc = giá cơ sở, hiện thừa).
  bool get hasTierPricing => tiers.length >= 2;

  /// Giá để HIỂN THỊ: giá cơ sở nếu đã cấu hình (>0); chưa đặt thì lấy giá bậc đầu tiên
  /// (bậc min_qty nhỏ nhất — tức giá khi mua ít nhất). Tránh hiện "0 ₫" với SP chỉ cấu hình bậc.
  num get displayPrice {
    if (price > 0) return price;
    for (final t in tiers) {
      if (t.price != null && t.price! > 0) return t.price!;
    }
    return price;
  }

  /// Có nhiều mức giá khác nhau theo số lượng → UI hiện "từ {displayPrice}".
  bool get hasPriceRange {
    final distinct = tiers.where((t) => t.price != null).map((t) => t.price).toSet();
    return distinct.length >= 2;
  }

  /// Đơn vị mặc định (nhỏ nhất) để thêm vào giỏ.
  ProductUnit? get defaultUnit => units.isNotEmpty ? units.first : null;
}
