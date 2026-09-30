import 'package:flutter_test/flutter_test.dart';

import 'package:xeca_driver/services/api_client.dart';
import 'package:xeca_driver/utils/uuid.dart';

void main() {
  test('Lỗi nghiệp vụ XECA: lấy mã từ message và giữ chi tiết lý do', () {
    final e = parseApiError({'code': 'EXECUTE_ERROR', 'message': 'VALIDATION', 'details': ['Thiếu ảnh', 'Dòng SP01 lệch']});
    expect(e.code, 'VALIDATION');
    expect(e.message, 'Chưa đủ thông tin theo quy trình');
    expect(e.details, ['Thiếu ảnh', 'Dòng SP01 lệch']);
    expect(e.toString(), contains('• Thiếu ảnh'));
  });

  test('Lỗi thường giữ nguyên thông điệp tiếng Việt từ server', () {
    final e = parseApiError({'code': 'EXECUTE_ERROR', 'message': 'Không tìm thấy dữ liệu'});
    expect(e.code, 'EXECUTE_ERROR');
    expect(e.message, 'Không tìm thấy dữ liệu');
    expect(e.details, isEmpty);
  });

  test('VERSION_CONFLICT được dịch để form tải lại', () {
    expect(parseApiError({'code': 'EXECUTE_ERROR', 'message': 'VERSION_CONFLICT'}).code, 'VERSION_CONFLICT');
  });

  test('op_id là UUID v4 và không trùng', () {
    final a = uuidV4(), b = uuidV4();
    expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(a), isTrue);
    expect(a == b, isFalse);
  });
}
