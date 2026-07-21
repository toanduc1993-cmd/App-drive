import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:btnet_member/models/cart_line.dart';
import 'package:btnet_member/providers/cart_provider.dart';

/// BUG: "Đặt lại đơn" dùng addLine (CỘNG DỒN) → giỏ đang có 10 chai, đơn cũ 2 chai,
/// bấm đặt lại ra 12 chai. Đặt lại đơn phải cho ra ĐÚNG đơn cũ → setLine (GHI ĐÈ).

const _region = 1;

CartLine _line({int product = 1, int unit = 1, int qty = 1, num price = 100000}) => CartLine(
      product: product,
      code: 'SP$product',
      name: 'Sản phẩm $product',
      price: price,
      unit: unit,
      unitName: 'Chai',
      quantity: qty,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('CartController.setLine — dùng cho Đặt lại đơn', () {
    test('giỏ có 10 chai, đặt lại đơn 2 chai → còn ĐÚNG 2 chai (không phải 12)', () {
      final cart = CartController();
      cart.addLine(_region, _line(qty: 10));
      cart.setLine(_region, _line(qty: 2));
      final lines = cart.linesFor(_region);
      expect(lines, hasLength(1));
      expect(lines.first.quantity, 2);
    });

    test('SP chưa có trong giỏ → thêm mới với đúng số lượng', () {
      final cart = CartController();
      cart.setLine(_region, _line(product: 7, qty: 3));
      expect(cart.linesFor(_region).single.quantity, 3);
    });

    test('cùng SP khác đơn vị tính = dòng KHÁC, không ghi đè lẫn nhau', () {
      final cart = CartController();
      cart.addLine(_region, _line(unit: 1, qty: 10));
      cart.setLine(_region, _line(unit: 2, qty: 2));
      expect(cart.linesFor(_region), hasLength(2));
      expect(cart.linesFor(_region).firstWhere((l) => l.unit == 1).quantity, 10);
    });

    test('đơn vị không hợp lệ (unit <= 0) → bỏ qua, không làm bẩn giỏ', () {
      final cart = CartController();
      cart.setLine(_region, _line(unit: 0));
      expect(cart.linesFor(_region), isEmpty);
    });

    test('addLine vẫn CỘNG DỒN như cũ (thêm từ trang SP) — không bị đổi hành vi', () {
      final cart = CartController();
      cart.addLine(_region, _line(qty: 10));
      cart.addLine(_region, _line(qty: 2));
      expect(cart.linesFor(_region).single.quantity, 12);
    });
  });

  group('CartController.removeLines — đặt một phần giỏ', () {
    test('chỉ xóa dòng vừa đặt, phần còn lại giữ nguyên', () {
      final cart = CartController();
      cart.addLine(_region, _line(product: 1, qty: 2));
      cart.addLine(_region, _line(product: 2, qty: 5));
      cart.addLine(_region, _line(product: 3, qty: 1));

      cart.removeLines(_region, [_line(product: 1), _line(product: 3)]);

      final left = cart.linesFor(_region);
      expect(left, hasLength(1));
      expect(left.single.product, 2);
      expect(left.single.quantity, 5);
    });

    test('khớp theo (product, unit) — dòng đã bị preview đổi giá vẫn xóa đúng', () {
      final cart = CartController();
      cart.addLine(_region, _line(product: 1, qty: 2, price: 100000));
      cart.applyPreviewPrices(_region, [
        {'product': 1, 'unit': 1, 'price': 88000}, // server chốt giá bậc
      ]);
      expect(cart.linesFor(_region).single.price, 88000);

      cart.removeLines(_region, [_line(product: 1, price: 100000)]); // giá cũ
      expect(cart.linesFor(_region), isEmpty);
    });

    test('danh sách rỗng → không đụng gì', () {
      final cart = CartController();
      cart.addLine(_region, _line());
      cart.removeLines(_region, []);
      expect(cart.linesFor(_region), hasLength(1));
    });

    test('giỏ tách theo khu vực: xóa ở KV này không ảnh hưởng KV khác', () {
      final cart = CartController();
      cart.addLine(_region, _line(product: 1, qty: 2));
      cart.addLine(2, _line(product: 1, qty: 7));
      cart.removeLines(_region, [_line(product: 1)]);
      expect(cart.linesFor(_region), isEmpty);
      expect(cart.linesFor(2).single.quantity, 7);
    });
  });
}
