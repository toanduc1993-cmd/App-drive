/// Một dòng trong giỏ hàng (giữ ở client, tách theo khu vực).
class CartLine {
  final int product;
  final String code;
  final String name;
  num price; // đổi theo bậc thang khi số lượng thay đổi (server preview quyết định)
  final int unit;
  final String unitName;
  final String? image;
  int quantity;

  CartLine({
    required this.product,
    required this.code,
    required this.name,
    required this.price,
    required this.unit,
    required this.unitName,
    this.image,
    this.quantity = 1,
  });

  num get lineTotal => price * quantity;

  /// Payload gửi lên preview/create_order (khớp lines BE).
  Map<String, dynamic> toApiLine() => {
        'product': product,
        'quantity': quantity,
        'price': price,
        'unit': unit,
      };

  Map<String, dynamic> toJson() => {
        'product': product,
        'code': code,
        'name': name,
        'price': price,
        'unit': unit,
        'unitName': unitName,
        'image': image,
        'quantity': quantity,
      };

  factory CartLine.fromJson(Map<String, dynamic> j) => CartLine(
        product: (j['product'] as num).toInt(),
        code: (j['code'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        price: (j['price'] as num?) ?? 0,
        unit: (j['unit'] as num).toInt(),
        unitName: (j['unitName'] ?? '').toString(),
        image: j['image']?.toString(),
        quantity: (j['quantity'] as num?)?.toInt() ?? 1,
      );
}
