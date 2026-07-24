import '../models/member_address.dart';
import '../models/member_profile.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../models/region.dart';
import 'api_client.dart';

/// Lớp gọi API `bt.member.*` (v2). Mỗi hàm map 1 model-method; body là danh sách
/// tham số vị trí (spread ở BE). Client KHÔNG gửi `customer` — BE tự phân giải.
class MemberApi {
  const MemberApi();

  Future<MemberProfile> profile() async {
    final data = await ApiClient.execute('bt.member', 'profile');
    return MemberProfile.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<({List<Region> regions, Region? current})> regions() async {
    final data = await ApiClient.execute('bt.member', 'regions');
    final map = (data as Map).cast<String, dynamic>();
    final regions = ((map['regions'] as List?) ?? const [])
        .map((e) => Region.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    final cur = (map['current'] as Map?)?.cast<String, dynamic>();
    return (regions: regions, current: cur != null ? Region.fromJson(cur) : null);
  }

  Future<Region> setRegion(int regionId) async {
    final data = await ApiClient.execute('bt.member', 'set_region', args: [
      {'region_id': regionId}
    ]);
    final cur = ((data as Map)['current'] as Map).cast<String, dynamic>();
    return Region.fromJson(cur);
  }

  Future<Map<String, dynamic>> creditSummary() async {
    final data = await ApiClient.execute('bt.member', 'credit_summary');
    return (data as Map).cast<String, dynamic>();
  }

  // ---- Catalog ----

  Future<List<Product>> catalogProducts({String? q, int? categoryId, int limit = 20, int offset = 0}) async {
    final data = await ApiClient.execute('bt.member.catalog', 'products', args: [
      {'q': q, 'category_id': categoryId, 'limit': limit, 'offset': offset}
    ]);
    return ((data as List?) ?? const [])
        .map((e) => Product.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  Future<Product> productDetail(int productId) async {
    final data = await ApiClient.execute('bt.member.catalog', 'product_detail', args: [
      {'product_id': productId}
    ]);
    return Product.fromJson((data as Map).cast<String, dynamic>());
  }

  /// PDP-02 — Toàn bộ ảnh của 1 SKU (gallery). → [{id, url, is_default, sort_order}].
  Future<List<String>> productImages(int productId) async {
    final data = await ApiClient.execute('bt.member.catalog', 'product_images', args: [productId]);
    return ((data as List?) ?? const [])
        .map((e) => ((e as Map)['url'] ?? '').toString())
        .where((u) => u.isNotEmpty)
        .toList();
  }

  Future<List<Map<String, dynamic>>> categories() async {
    final data = await ApiClient.execute('bt.member.catalog', 'categories');
    return ((data as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
  }

  // ---- Cart / Order ----

  Future<Map<String, dynamic>> preview(List<Map<String, dynamic>> lines) async {
    final data = await ApiClient.execute('bt.member.cart', 'preview', args: [
      {'lines': lines}
    ]);
    return (data as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> createOrder({
    required List<Map<String, dynamic>> lines,
    String? notes,
    int? address,
    String? expectedDelivery,
  }) async {
    final data = await ApiClient.execute('bt.member.order', 'create_order', args: [
      {'lines': lines, 'notes': notes, 'address': address, 'expected_delivery': expectedDelivery}
    ]);
    return (data as Map).cast<String, dynamic>();
  }

  /// ORD-03 — Đặt lại đơn cũ → danh sách dòng để nạp vào giỏ.
  Future<List<Map<String, dynamic>>> reorder(int orderId) async {
    final data = await ApiClient.execute('bt.member.cart', 'reorder', args: [
      {'order_id': orderId}
    ]);
    final lines = ((data as Map)['lines'] as List?) ?? const [];
    return lines.map((e) => (e as Map).cast<String, dynamic>()).toList();
  }

  /// [group] = confirmed | delivering | delivered | canceled (null = tất cả nhóm hiển thị).
  Future<List<OrderSummary>> orders({List<dynamic> domain = const [], int limit = 20, int offset = 0, String? group}) async {
    final data = await ApiClient.execute('bt.member.order', 'orders', args: [
      domain,
      {'limit': limit, 'offset': offset, if (group != null) 'group': group}
    ]);
    return ((data as List?) ?? const [])
        .map((e) => OrderSummary.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  Future<Map<String, dynamic>> readOrder(int id) async {
    final data = await ApiClient.execute('bt.member.order', 'read_order', args: [id]);
    return (data as Map).cast<String, dynamic>();
  }

  Future<bool> cancelOrder(int id) async {
    final data = await ApiClient.execute('bt.member.order', 'cancel_order', args: [id]);
    return data == true;
  }

  // ---- Loyalty / Finance ----

  Future<Map<String, dynamic>> wallet() async {
    final data = await ApiClient.execute('bt.member.loyalty', 'wallet');
    return (data as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> financeSummary() async {
    final data = await ApiClient.execute('bt.member.finance', 'summary');
    return (data as Map).cast<String, dynamic>();
  }

  /// §4.10 — Lịch sử tích/tiêu điểm.
  Future<List<Map<String, dynamic>>> pointsHistory() async {
    final data = await ApiClient.execute('bt.member.loyalty', 'history', args: [[], {'limit': 50}]);
    return ((data as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
  }

  /// §4.11 — Hạng thành viên hiện tại → tên/mã (hoặc null).
  Future<Map<String, dynamic>?> tier() async {
    final data = await ApiClient.execute('bt.member.loyalty', 'tier');
    return ((data as Map)['tier'] as Map?)?.cast<String, dynamic>();
  }

  // ---- Promotion ----

  Future<List<Map<String, dynamic>>> promotions() async {
    final data = await ApiClient.execute('bt.member.promotion', 'list');
    return ((data as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
  }

  // ---- Nội dung: bài viết khuyến mại + banner ----

  /// [category] = promotion | news | guide | policy (null = tất cả loại).
  Future<List<Map<String, dynamic>>> posts({int limit = 20, String? category}) async {
    final data = await ApiClient.execute('bt.member.post', 'published', args: [
      {'limit': limit, if (category != null) 'category': category}
    ]);
    return ((data as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
  }

  Future<Map<String, dynamic>> postDetail(int id) async {
    final data = await ApiClient.execute('bt.member.post', 'detail', args: [
      {'id': id}
    ]);
    return (data as Map).cast<String, dynamic>();
  }

  Future<List<Map<String, dynamic>>> banners() async {
    final data = await ApiClient.execute('bt.member.banner', 'active_banners');
    return ((data as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
  }

  // ---- Báo cáo (§4.12) ----

  Future<Map<String, dynamic>> reportTopProducts({int months = 6, int limit = 10}) async {
    final data = await ApiClient.execute('bt.member.report', 'top_products', args: [
      {'months': months, 'limit': limit}
    ]);
    return (data as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> reportFinance() async {
    final data = await ApiClient.execute('bt.member.report', 'finance');
    return (data as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> reportLoyalty({int months = 6}) async {
    final data = await ApiClient.execute('bt.member.report', 'loyalty', args: [
      {'months': months}
    ]);
    return (data as Map).cast<String, dynamic>();
  }

  // ---- Support ----

  Future<List<Map<String, dynamic>>> faq() async {
    final data = await ApiClient.execute('bt.member.support', 'faq');
    return ((data as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
  }

  Future<Map<String, dynamic>> contacts() async {
    final data = await ApiClient.execute('bt.member.support', 'contacts');
    return (data as Map).cast<String, dynamic>();
  }

  // ---- Account ----

  Future<void> changePassword(String oldPass, String newPass) async {
    await ApiClient.execute('bt.member', 'change_password', args: [
      {'old_password': oldPass, 'new_password': newPass}
    ]);
  }

  Future<void> updateProfile({String? addressRaw, String? contactNumber, String? billingName}) async {
    await ApiClient.execute('bt.member', 'update_profile', args: [
      {'address_raw': addressRaw, 'contact_number': contactNumber, 'billing_name': billingName}
    ]);
  }

  // ---- Sổ địa chỉ giao hàng (ACC §4.6) ----

  Future<List<Map<String, dynamic>>> addressProvinces() async {
    final data = await ApiClient.execute('bt.member.address', 'provinces');
    return ((data as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
  }

  Future<List<Map<String, dynamic>>> addressWards(int provinceId) async {
    final data = await ApiClient.execute('bt.member.address', 'wards', args: [
      {'province_id': provinceId}
    ]);
    return ((data as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
  }

  Future<List<MemberAddress>> addresses() async {
    final data = await ApiClient.execute('bt.member.address', 'list');
    return ((data as List?) ?? const [])
        .map((e) => MemberAddress.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  Future<MemberAddress> addressCreate({
    required int wardId,
    required String line1,
    String? label,
    String? contactName,
    String? contactNumber,
    bool isDefault = false,
  }) async {
    final data = await ApiClient.execute('bt.member.address', 'create', args: [
      {
        'ward_id': wardId, 'line1': line1, 'label': label,
        'contact_name': contactName, 'contact_number': contactNumber,
        'is_default': isDefault,
      }
    ]);
    return MemberAddress.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<MemberAddress> addressUpdate({
    required int id,
    int? wardId,
    String? line1,
    String? label,
    String? contactName,
    String? contactNumber,
    bool? isDefault,
  }) async {
    final data = await ApiClient.execute('bt.member.address', 'update', args: [
      {
        'id': id, 'ward_id': wardId, 'line1': line1, 'label': label,
        'contact_name': contactName, 'contact_number': contactNumber,
        'is_default': isDefault,
      }
    ]);
    return MemberAddress.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<void> addressRemove(int id) async {
    await ApiClient.execute('bt.member.address', 'remove_address', args: [
      {'id': id}
    ]);
  }

  // ---- App version (bắt buộc cập nhật) ----

  /// Trả cấu hình phiên bản; gửi kèm [build] để server tự kết luận `force`.
  Future<Map<String, dynamic>> appVersion({int? build}) async {
    final data = await ApiClient.execute('bt.member.app', 'version', args: [
      {'build': build, 'platform': 'mobile'}
    ]);
    return (data as Map).cast<String, dynamic>();
  }

  // ---- Notification ----

  Future<List<Map<String, dynamic>>> inbox() async {
    final data = await ApiClient.execute('bt.member.notification', 'inbox');
    // BE trả { new_count, notifications: [...] } — lấy danh sách notifications.
    final map = (data as Map?)?.cast<String, dynamic>() ?? const {};
    final list = (map['notifications'] as List?) ?? const [];
    return list.map((e) => (e as Map).cast<String, dynamic>()).toList();
  }

  Future<void> markRead(int id) async {
    await ApiClient.execute('bt.member.notification', 'mark_read', args: [id]);
  }

  Future<void> registerDevice(String token, String platform) async {
    await ApiClient.execute('bt.member.notification', 'register_device', args: [
      {'token': token, 'platform': platform}
    ]);
  }
}
