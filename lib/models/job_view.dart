import 'package:intl/intl.dart';

import '../utils/format.dart';
import 'models.dart';

/// Đợt B — cách ứng dụng đọc một đơn để hiện cho tài xế: nhóm trên danh sách, tên hàng chính, nút trên thẻ, "việc của bạn bây
/// giờ / sau đó", màn "Xong". Toàn hàm thuần (kiểm thử được), không gọi máy chủ.

// ── Hàng trong đơn ────────────────────────────────────────────────────────────

/// Một mặt hàng = các dòng (lô) cùng mã hàng.
class Product {
  final String code;
  final String name;
  final String? unit;
  final num qty;
  final num? weight;
  final List<ReqLine> lots;
  const Product(this.code, this.name, this.unit, this.qty, this.weight, this.lots);
}

/// Gom dòng theo mã hàng, giữ thứ tự xuất hiện. Không cộng lẫn đơn vị giữa các mặt hàng.
List<Product> productsOf(List<ReqLine> lines) {
  final byCode = <String, List<ReqLine>>{};
  for (final l in lines) {
    byCode.putIfAbsent(l.productCode.isEmpty ? l.productName : l.productCode, () => []).add(l);
  }
  return [
    for (final ls in byCode.values)
      Product(
        ls.first.productCode,
        ls.first.productName.trim().isNotEmpty ? ls.first.productName.trim() : ls.first.productCode,
        ls.first.unit,
        ls.fold<num>(0, (a, l) => a + l.qty),
        ls.every((l) => l.weight == null) ? null : ls.fold<num>(0, (a, l) => a + (l.weight ?? 0)),
        ls,
      ),
  ];
}

/// Mặt hàng chính = nặng nhất (không có khối lượng thì mặt hàng đầu tiên).
Product? mainProductOf(List<Product> ps) {
  if (ps.isEmpty) return null;
  final withW = ps.where((p) => p.weight != null).toList();
  if (withW.isEmpty) return ps.first;
  return withW.reduce((a, b) => b.weight! > a.weight! ? b : a);
}

/// Tóm tắt hàng cho thẻ đơn và đầu màn chi tiết.
class GoodsSummary {
  /// Tên mặt hàng chính; null = không biết (máy chủ cũ, chưa có chi tiết đã lưu).
  final String? main;
  final int count;
  final List<String> names;
  final num? weight;
  final String? packs;
  const GoodsSummary({this.main, this.count = 0, this.names = const [], this.weight, this.packs});

  /// "Nước rửa chén 3,6kg" / phần "và 2 mặt hàng khác" tách riêng để in đậm phần tên.
  String? get rest => main == null || count <= 1 ? null : 'và ${count - 1} mặt hàng khác';

  /// "979,6 kg · 3 mặt hàng" — có số kiện thì "8 kiện · 312,5 kg".
  String get sizeLine => [
        if (packs != null) '$packs kiện',
        if (weight != null) '${formatQty(weight)} kg',
        if (packs == null && count > 0) '$count mặt hàng',
      ].join(' · ');
}

/// Ưu tiên trường máy chủ gửi trong `my_jobs` (đợt B); máy chủ cũ thì lấy từ chi tiết đã lưu trên máy (tải sẵn khi mở danh sách).
GoodsSummary summaryOf(Job j, {RequestDetail? cached}) {
  if (j.mainProduct != null) {
    return GoodsSummary(
        main: j.mainProduct, count: j.productCount ?? 1, names: j.productNames, weight: j.totalWeight, packs: j.packsTotal);
  }
  final lines = cached?.lines ?? const <ReqLine>[];
  if (lines.isEmpty) return GoodsSummary(weight: j.totalWeight, packs: j.packsTotal);
  final ps = productsOf(lines);
  return GoodsSummary(
    main: mainProductOf(ps)?.name,
    count: ps.length,
    names: ps.map((p) => p.name).take(5).toList(),
    weight: j.totalWeight,
    packs: j.packsTotal,
  );
}

// ── Nhóm trên danh sách và nút trên thẻ ───────────────────────────────────────

enum JobGroup { newJob, doNow, waiting, done }

/// Thứ tự ưu tiên khi đơn có nhiều thao tác: thao tác "đi tiếp" đứng trước, các lối rẽ (không nhận, báo thiếu, không giao
/// được) không lên thẻ.
const _primaryOrder = [
  'accept_hn', 'schedule', 'pick_up', 'request_handover', 'receive_handover', 'confirm_diff_report', 'start_transit',
  'request_stock_in', 'receive_px', 'ship', 'deliver', 'complete',
];

/// Đơn đã nhận việc nhưng kho tổng chưa báo xuất kho, hoặc đang chờ kho sửa phiếu sau khi báo thiếu: máy chủ vẫn trả nút
/// "Nhận hàng" nhưng bấm sẽ bị từ chối — ứng dụng coi là đang chờ kho. [cached]: chi tiết đã lưu, dùng khi `my_jobs` của máy chủ
/// cũ không có hai thông tin này. Không biết gì (máy chủ cũ, chưa lưu chi tiết) thì không chặn, để máy chủ quyết.
bool waitingStock(Job j, {Job? cached}) {
  if (j.leg != 1 || j.status != 'hn_accepted') return false;
  final shipped = j.shippedReportNo ?? cached?.shippedReportNo;
  if (shipped != null && shipped <= 0) return true;
  return j.shortageKnown ? j.shortagePending : (cached?.shortagePending ?? false);
}

/// Thao tác chính của đơn với tài xế này; null = chưa tới lượt.
/// [pendingDiff]: có biên bản chênh lệch tại bến đang chờ (máy chủ trả nút này suốt từ lúc bàn giao tới khi đóng đơn).
String? primaryAction(Job j, {bool pendingDiff = false, Job? cached}) {
  final stock = waitingStock(j, cached: cached);
  for (final a in _primaryOrder) {
    if (!j.actions.contains(a)) continue;
    if (a == 'confirm_diff_report' && !pendingDiff) continue;
    if ((a == 'pick_up' || a == 'report_pickup_diff') && stock) continue;
    return a;
  }
  return null;
}

/// Chữ trên nút của thẻ đơn (vào thẳng thao tác).
String cardButton(String action) => switch (action) {
      'accept_hn' => 'Xem việc mới',
      'schedule' => 'Hẹn giờ nhận ở bến',
      'pick_up' => 'Nhận hàng ở kho',
      'request_handover' => 'Tôi đã tới bến',
      'receive_handover' => 'Nhận hàng tại bến',
      'confirm_diff_report' => 'Xem biên bản chênh lệch',
      'start_transit' || 'request_stock_in' => 'Đã về tới kho',
      'receive_px' || 'ship' => 'Nhận hàng xuất kho',
      'deliver' => 'Giao cho bưu điện',
      'complete' => 'Chụp phiếu, hoàn tất',
      _ => 'Xem đơn',
    };

/// Tài xế XECA đã báo tới bến, đang chờ tài xế đối tác gõ mã: chi tiết đơn mở lại được màn mã 6 số (không phải "chưa tới lượt").
bool showingHandoverCode(Job j) => j.leg == 1 && j.iAmXeca && !j.iAmPartner && j.status == 'awaiting_handover';

/// Phần việc của tài xế này đã xong (đơn có thể chưa đóng: tài xế XECA giao ở bến xong là xong phần mình).
bool myPartDone(Job j) {
  const terminal = ['closed', 'completed', 'archived', 'returned', 'cancelled', 'rejected'];
  if (terminal.contains(j.status)) return true;
  if (j.leg == 1 && j.iAmXeca && !j.iAmPartner) {
    return const ['handed_over', 'in_transit', 'awaiting_stock_in'].contains(j.status);
  }
  if (j.leg == 1) return j.status == 'awaiting_stock_in';
  return false;
}

JobGroup groupOf(Job j, {bool pendingDiff = false, Job? cached}) {
  final a = primaryAction(j, pendingDiff: pendingDiff, cached: cached);
  if (a == 'accept_hn') return JobGroup.newJob;
  if (a != null) return JobGroup.doNow;
  if (myPartDone(j)) return JobGroup.done;
  return JobGroup.waiting;
}

/// Chữ ngắn trên thẻ khi chưa tới lượt: "Chờ kho tổng xuất hàng".
String waitingChip(Job j, {Job? cached}) {
  final p = partnerName(j);
  if (j.leg == 1 && j.status == 'hn_accepted' && (j.shortageKnown ? j.shortagePending : (cached?.shortagePending ?? false))) {
    return 'Chờ kho sửa phiếu';
  }
  return switch (j.status) {
    'waiting_confirm' => j.leg == 1 ? 'Chờ $p xác nhận đơn' : 'Chờ kho $p xác nhận',
    'confirmed' => j.leg == 1 ? 'Chờ $p hẹn giờ nhận' : 'Chờ kho $p gán chuyến',
    'scheduled' => 'Chờ điều phối giao tài xế XECA',
    'hn_assigned' => 'Chờ tài xế XECA nhận việc',
    'hn_accepted' => 'Chờ kho tổng xuất hàng',
    'picked_up' => 'Tài xế XECA đang chở ra bến',
    'awaiting_handover' => j.iAmXeca ? 'Chờ tài xế $p nhận hàng' : 'Tài xế XECA đã tới bến',
    'handover_refused' => 'Chờ điều phối XECA xử lý',
    'handed_over' || 'in_transit' => 'Đang chở về kho $p',
    'awaiting_stock_in' => 'Chờ kho $p nhập hàng',
    'assigned' => 'Chờ kho in phiếu xuất kho',
    'shipped' => 'Đang giao bưu điện',
    'delivered' => 'Chờ chụp phiếu đã ký',
    _ => j.statusText,
  };
}

String partnerName(Job j) => (j.hubPartner ?? '').trim().isEmpty ? 'đối tác' : j.hubPartner!.trim();
String stationName(Job j) => (j.stationName ?? '').trim().isEmpty ? 'bến xe' : j.stationName!.trim();

/// Nhãn loại chuyến: "Về kho Sao Nghệ" / "Đi bưu điện".
String kindLabel(Job j) => j.leg == 1 ? 'Về kho ${partnerName(j)}' : 'Đi bưu điện';

final _hm = DateFormat('HH:mm');
final _dm = DateFormat('dd/MM');

/// "hôm nay", "ngày mai 23/12", "hôm qua", "25/12".
String dayWord(DateTime d, DateTime now) {
  final a = DateTime(d.year, d.month, d.day), b = DateTime(now.year, now.month, now.day);
  final diff = a.difference(b).inDays;
  if (diff == 0) return 'hôm nay';
  if (diff == 1) return 'ngày mai ${_dm.format(d)}';
  if (diff == -1) return 'hôm qua';
  return _dm.format(d);
}

DateTime? _t(String? s) => s == null ? null : DateTime.tryParse(s)?.toLocal();

/// Mốc giờ góc phải thẻ đơn.
String timeLabel(Job j, DateTime now) {
  if (j.leg == 2) {
    final d = _t(j.requestedDate);
    return d == null ? '' : 'Giao ${dayWord(d, now)}';
  }
  if (j.iAmXeca && !j.iAmPartner) {
    final arrive = _t(j.hnArriveTime);
    if (arrive != null) return 'Giao ở bến ${_hm.format(arrive)}${_sameDay(arrive, now) ? '' : ' ${dayWord(arrive, now)}'}';
    final d = _t(j.requestedDate);
    return d == null ? '' : _cap(dayWord(d, now));
  }
  final pick = _t(j.pickupTime);
  if (pick == null) return 'Chưa hẹn giờ';
  return 'Ở bến ${_hm.format(pick)} ${dayWord(pick, now)}';
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Dòng nơi lấy / nơi giao trên thẻ.
String routeLine(Job j, GoodsSummary g) {
  if (j.leg == 2) {
    return g.names.isEmpty ? 'Lấy ở ${j.pickup.name}' : 'Lấy ở ${j.pickup.name}: ${g.names.join(', ')}';
  }
  if (j.iAmXeca && !j.iAmPartner) return 'Lấy ở ${j.pickup.name}, giao xe ${partnerName(j)} ở ${stationName(j)}';
  return 'Nhận từ tài xế XECA ở ${stationName(j)}, chở về ${j.drop.name}';
}

// Phần địa chỉ là cấp xã: "Xã …", "Phường …", "Thị trấn …", "Đặc khu …" (cả dạng viết tắt "X.", "P.", "TT.").
// Cùng quy tắc với communeOf / postName ở máy chủ (lib/zalo-basic.js, ycbs03.3).
final _commune = RegExp(r'^(xã|phường|thị trấn|đặc khu|x\.|p\.|tt\.)\s*\S', caseSensitive: false, unicode: true);

/// Phần cấp xã của [address] (tách theo dấu phẩy); không có thì ''.
String communeOf(String? address) =>
    (address ?? '').split(',').map((x) => x.trim()).firstWhere(_commune.hasMatch, orElse: () => '');

/// Tên bưu điện (1.3.0+21): trên chính thức mọi điểm giao chặng 2 đều tên "Bưu điện" — tên trống hoặc đúng bằng "Bưu điện" thì
/// ghép xã lấy từ địa chỉ ("Bưu điện Xã Vạn An"); không tách được xã thì ghép cả địa chỉ. Tên đã đầy đủ thì giữ nguyên.
/// Địa chỉ đã bắt đầu bằng "Bưu điện …" thì dùng luôn phần đầu đó (1.3.0+22, cùng quy tắc máy chủ ycbs03.4-rc.2).
String postName(Place p) {
  final name = p.name.trim();
  final generic = name.isEmpty || name == '—' || name.toLowerCase() == 'bưu điện';
  if (!generic) return name;
  final addr = (p.address ?? '').trim();
  // 1.3.0+22: địa chỉ đã bắt đầu bằng "Bưu điện …" thì dùng luôn phần đó làm tên ("Bưu điện Cửa Lò"), không lặp "Bưu điện Bưu điện".
  final head = addr.split(',').first.trim();
  if (head.toLowerCase().startsWith('bưu điện') && head.length > 'bưu điện'.length) return head;
  final c = communeOf(addr);
  final where = c.isNotEmpty ? c : addr;
  return where.isEmpty ? 'Bưu điện' : 'Bưu điện $where';
}

/// Tên nơi giao để hiện cho tài xế: chặng 2 = tên bưu điện theo [postName]; chặng 1 = tên kho như máy chủ gửi.
String dropName(Job j) => j.leg == 2 ? postName(j.drop) : j.drop.name;

/// Tên in to nhất trên thẻ: đơn đi bưu điện = tên bưu điện; đơn về kho = tên hàng chính (máy chủ cũ: điểm đến).
({String head, String? rest}) cardTitle(Job j, GoodsSummary g) {
  if (j.leg == 2) return (head: dropName(j), rest: null);
  if (g.main == null) return (head: j.drop.name, rest: null);
  return (head: g.main!, rest: g.rest);
}

/// Dòng cỡ hàng dưới tên hàng ở chi tiết đơn (1.3.0+22): "13,56 kg · 2 mặt hàng", có số kiện thì thêm "· 8 kiện".
String detailSizeLine(GoodsSummary g, int count) => [
      if (g.weight != null) '${formatQty(g.weight)} kg',
      '$count mặt hàng',
      if (g.packs != null) '${g.packs} kiện',
    ].join(' · ');

/// Đã lấy hàng (1.3.0+22): chi tiết đơn chỉ còn hiện nơi giao. Tài xế XECA: đã nhận ở kho tổng; tài xế đối tác chặng 1: đã nhận
/// tại bến; chặng 2: đã nhận hàng xuất kho.
bool pickedUp(Job j) {
  final s = j.status;
  if (j.leg == 2) return !const ['waiting_confirm', 'confirmed', 'assigned'].contains(s);
  if (j.iAmXeca && !j.iAmPartner) {
    return !const ['waiting_confirm', 'confirmed', 'rejected', 'scheduled', 'hn_assigned', 'hn_accepted'].contains(s);
  }
  return const ['handed_over', 'in_transit', 'awaiting_stock_in', 'closed'].contains(s);
}

/// Mã đơn trên thẻ (1.3.0+22): "Đơn 00513"; [full] (hai đơn đang hiện trùng 5 số cuối) thì mã đầy đủ.
String cardCode(Job j, {bool full = false}) => full ? 'Đơn ${j.code}' : 'Đơn ${splitCode(j.code).tail}';

/// 5 số cuối bị trùng giữa các đơn đang hiện.
Set<String> duplicateTails(Iterable<Job> jobs) {
  final seen = <String>{}, dup = <String>{};
  for (final j in {for (final j in jobs) j.id: j}.values) {
    if (!seen.add(splitCode(j.code).tail)) dup.add(splitCode(j.code).tail);
  }
  return dup;
}

/// Việc mới cần lấy sớm nhất (băng "N việc mới chờ bạn nhận"): giờ phải có mặt ở bến, không có thì ngày lấy hàng.
Job? earliestNew(List<Job> news) {
  if (news.isEmpty) return null;
  DateTime? at(Job j) => _t(j.hnArriveTime) ?? _t(j.pickupTime) ?? _t(j.requestedDate);
  final sorted = [...news]..sort((a, b) {
      final x = at(a), y = at(b);
      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;
      return x.compareTo(y);
    });
  return sorted.first;
}

/// Mã đơn tách phần đầu và 5 số cuối (in đậm).
({String head, String tail}) splitCode(String code) =>
    code.length <= 5 ? (head: '', tail: code) : (head: code.substring(0, code.length - 5), tail: code.substring(code.length - 5));

/// Ô tìm: số → theo đuôi mã đơn; chữ → theo tên hàng / nơi giao.
bool matchesSearch(Job j, GoodsSummary g, String query) {
  final q = foldVi(query.trim());
  if (q.isEmpty) return true;
  if (RegExp(r'^\d+$').hasMatch(q)) return j.code.replaceAll(RegExp(r'\D'), '').endsWith(q) || j.code.contains(q);
  final hay = foldVi([j.code, j.drop.name, dropName(j), j.pickup.name, g.main ?? '', ...g.names].join(' '));
  return q.split(RegExp(r'\s+')).every(hay.contains);
}

/// Chữ thường, bỏ dấu tiếng Việt — gõ "nuoc rua" vẫn tìm được "Nước rửa".
String foldVi(String s) {
  const from = 'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
  const to = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
  final lower = s.toLowerCase();
  final b = StringBuffer();
  for (final ch in lower.split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString();
}

// ── Màn "Xong" ────────────────────────────────────────────────────────────────

/// Sau một thao tác thành công: đã xong gì, việc tiếp theo, nút đi tiếp.
class DoneInfo {
  final String title;
  final String nextTitle;
  final String? nextSub;
  /// Nút chính: 'directions_station' | 'directions_drop' | 'directions_post' | null (chỉ "Về danh sách việc").
  final String? go;
  const DoneInfo(this.title, this.nextTitle, {this.nextSub, this.go});
}

DoneInfo doneInfo(String action, Job j) {
  final p = partnerName(j);
  final arrive = _t(j.hnArriveTime);
  final pick = _t(j.pickupTime);
  return switch (action) {
    'accept_hn' => DoneInfo('Đã nhận việc', 'Nhận hàng ở ${j.pickup.name}', nextSub: 'Khi kho xuất hàng xong, điện thoại sẽ báo'),
    'decline_hn' => const DoneInfo('Đã báo không nhận việc', 'Không còn việc ở đơn này', nextSub: 'Điều phối sẽ giao cho người khác'),
    'pick_up' => DoneInfo('Đã nhận hàng ở kho', 'Chở hàng tới ${stationName(j)}',
        nextSub: arrive == null ? 'Giao cho xe $p' : 'Giao cho xe $p trước ${_hm.format(arrive)}', go: 'directions_station'),
    'report_pickup_diff' => const DoneInfo('Đã báo thiếu hàng cho kho', 'Chờ kho sửa lại phiếu',
        nextSub: 'Phiếu sửa xong, điện thoại báo và bạn quay lại bấm xác nhận nhận hàng'),
    'schedule' => DoneInfo('Đã chốt lịch', pick == null ? 'Nhận hàng ở bến' : 'Nhận hàng ở bến ${_hm.format(pick)} ${dayWord(pick, DateTime.now())}',
        nextSub: 'Tài xế XECA tới bến, điện thoại sẽ báo'),
    'receive_handover' => DoneInfo('Đã nhận hàng tại bến', 'Chở hàng về ${j.drop.name}',
        nextSub: 'Về tới kho thì bấm "Đã về tới kho"', go: 'directions_drop'),
    'refuse_handover' => const DoneInfo('Đã từ chối nhận hàng', 'Chờ điều phối XECA gọi', nextSub: 'Điều phối sẽ gọi cho hai bên để xử lý'),
    'confirm_diff_report' => const DoneInfo('Đã xác nhận biên bản', 'Không còn việc ở đơn này'),
    'start_transit' || 'request_stock_in' => DoneInfo('Đã báo kho nhập hàng', 'Không còn việc ở đơn này',
        nextSub: 'Kho $p đếm và nhập hàng là xong'),
    'receive_px' || 'ship' => DoneInfo('Đã nhận hàng xuất kho', 'Giao cho ${dropName(j)}', go: 'directions_post'),
    'deliver' => const DoneInfo('Đã lưu phần đã giao', 'Chụp phiếu đã ký, hoàn tất', nextSub: 'Đơn nằm ở "Cần làm ngay" với nút "Chụp phiếu, hoàn tất"'),
    'complete' => DoneInfo('Đã giao xong, hoàn tất đơn', 'Mang liên phiếu giấy về nộp cho kho $p'),
    'delivery_failed' => const DoneInfo('Đã báo không giao được', 'Giao lại sau', nextSub: 'Đơn vẫn nằm trong "Việc của tôi". Kho và điều phối đã được báo'),
    _ => const DoneInfo('Đã xong', 'Xem việc tiếp theo trong danh sách'),
  };
}

/// Giờ phần việc của tài xế xong (để gom "Đã xong hôm nay"): trường máy chủ mới, không có thì giờ cập nhật đơn.
DateTime? doneAt(Job j) => _t(j.myDoneAt) ?? _t(j.updatedAt);

// ── Màn chờ (09) ──────────────────────────────────────────────────────────────

/// "Đang chờ kho tổng xuất hàng" + nút sẽ hiện khi tới lượt ("Nhận hàng ở kho"); null = phần mình không còn việc.
({String who, String? next}) waitingOf(Job j) {
  final chip = waitingChip(j);
  if (chip == 'Chờ kho sửa phiếu') return (who: 'kho sửa lại phiếu sau khi bạn báo thiếu', next: 'Nhận hàng ở kho');
  final who = chip.startsWith('Chờ ') ? chip.substring(4) : chip[0].toLowerCase() + chip.substring(1);
  final s = j.status;
  String? next;
  if (j.leg == 2) {
    if (const ['waiting_confirm', 'confirmed', 'assigned'].contains(s)) next = 'Nhận hàng xuất kho';
    if (s == 'delivered') next = 'Chụp phiếu, hoàn tất';
  } else if (j.iAmXeca && !j.iAmPartner) {
    if (const ['waiting_confirm', 'confirmed', 'scheduled', 'hn_assigned', 'hn_accepted'].contains(s)) next = 'Nhận hàng ở kho';
  } else {
    if (s == 'waiting_confirm') next = 'Hẹn giờ nhận ở bến';
    if (const ['confirmed', 'scheduled', 'hn_assigned', 'hn_accepted', 'picked_up', 'awaiting_handover'].contains(s)) next = 'Nhận hàng tại bến';
  }
  return (who: who, next: next);
}
