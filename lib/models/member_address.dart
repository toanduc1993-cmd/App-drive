/// Địa chỉ giao hàng của thành viên (junction bt_member_address + res_address).
class MemberAddress {
  final int id; // id bản ghi liên kết (bt_member_address)
  final int addressId; // res_address.id (dùng khi lên đơn: order.address)
  final String label;
  /// Người nhận gắn theo TỪNG địa chỉ; rỗng ⇒ khi đặt đơn dùng tên/SĐT khách hàng.
  final String contactName;
  final String contactNumber;
  final bool isDefault;
  final String line1;
  final String ward;
  final int? wardId;
  final String province;
  final int? provinceId;
  final String displayText;

  const MemberAddress({
    required this.id,
    required this.addressId,
    this.label = '',
    this.contactName = '',
    this.contactNumber = '',
    this.isDefault = false,
    this.line1 = '',
    this.ward = '',
    this.wardId,
    this.province = '',
    this.provinceId,
    this.displayText = '',
  });

  factory MemberAddress.fromJson(Map<String, dynamic> j) => MemberAddress(
        id: (j['id'] as num).toInt(),
        addressId: (j['address_id'] as num?)?.toInt() ?? 0,
        label: (j['label'] ?? '').toString(),
        contactName: (j['contact_name'] ?? '').toString(),
        contactNumber: (j['contact_number'] ?? '').toString(),
        isDefault: j['is_default'] == true,
        line1: (j['line1'] ?? '').toString(),
        ward: (j['ward'] ?? '').toString(),
        wardId: (j['ward_id'] as num?)?.toInt(),
        province: (j['province'] ?? '').toString(),
        provinceId: (j['province_id'] as num?)?.toInt(),
        displayText: (j['display_text'] ?? '').toString(),
      );

  /// Dòng "người nhận · SĐT" để hiển thị; rỗng nếu địa chỉ chưa khai báo người nhận.
  String get contactLine =>
      [contactName, contactNumber].where((e) => e.isNotEmpty).join(' · ');
}
