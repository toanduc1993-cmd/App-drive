import 'job_view.dart';
import 'models.dart';

/// Đợt B mục 2b — "đếm đến đâu xong đến đó" ở nhận hàng tại kho (bước 7) và tại bến (bước 9).
/// Toàn hàm thuần: trạng thái từng mặt hàng, đối chiếu khi kho sửa phiếu, dựng dữ liệu gửi máy chủ (một lần, đủ mọi dòng).

/// Số đã đếm của một dòng (một lô).
class LineCount {
  /// Số phải nhận lúc đếm (để biết kho có sửa phiếu sau đó không).
  final num expected;
  final num counted;
  const LineCount(this.expected, this.counted);
  bool get short => counted < expected;
  Map<String, dynamic> toJson() => {'e': expected, 'c': counted};
  factory LineCount.fromJson(Map j) => LineCount(j['e'] as num? ?? 0, j['c'] as num? ?? 0);
}

/// Phần ghi thiếu của một mặt hàng: lý do (nút + ghi thêm) và ảnh chỗ thiếu.
class ShortInfo {
  final String? chip;
  final String note;
  final List<Photo> photos;
  const ShortInfo({this.chip, this.note = '', this.photos = const []});
  Map<String, dynamic> toJson() => {'chip': chip, 'note': note, 'photos': photos.map(photoToStore).toList()};
  factory ShortInfo.fromJson(Map j) => ShortInfo(
        chip: j['chip'] as String?,
        note: '${j['note'] ?? ''}',
        photos: (j['photos'] as List? ?? const []).whereType<Map>().map(photoFromStore).toList(),
      );
}

/// Ảnh lưu trên máy: giữ cả đường dẫn tệp khi chưa tải lên.
Map<String, dynamic> photoToStore(Photo p) => {...p.toJson(), if (p.localPath != null) 'local': p.localPath};
Photo photoFromStore(Map j) {
  final p = Photo.fromJson(j);
  return Photo(p.url == 'null' ? '' : p.url, p.kind, localPath: j['local'] as String?, takenAt: p.takenAt, lat: p.lat, lng: p.lng);
}

/// Bản đếm dở của một đơn ở một bước, của một tài khoản.
class CountDraft {
  final Map<String, LineCount> lines;
  /// Theo khoá mặt hàng ([productKey]).
  final Map<String, ShortInfo> shorts;
  final List<Photo> goodsPhotos;
  const CountDraft({this.lines = const {}, this.shorts = const {}, this.goodsPhotos = const []});

  CountDraft copyWith({Map<String, LineCount>? lines, Map<String, ShortInfo>? shorts, List<Photo>? goodsPhotos}) =>
      CountDraft(lines: lines ?? this.lines, shorts: shorts ?? this.shorts, goodsPhotos: goodsPhotos ?? this.goodsPhotos);

  bool get isEmpty => lines.isEmpty && goodsPhotos.isEmpty;

  /// Mọi ảnh còn nằm trên máy (chưa tải lên).
  List<Photo> get allPhotos => [...goodsPhotos, for (final s in shorts.values) ...s.photos];

  Map<String, dynamic> toJson() => {
        'lines': {for (final e in lines.entries) e.key: e.value.toJson()},
        'shorts': {for (final e in shorts.entries) e.key: e.value.toJson()},
        'goods': goodsPhotos.map(photoToStore).toList(),
      };
  factory CountDraft.fromJson(Map j) => CountDraft(
        lines: {for (final e in (j['lines'] as Map? ?? const {}).entries) '${e.key}': LineCount.fromJson(e.value as Map)},
        shorts: {for (final e in (j['shorts'] as Map? ?? const {}).entries) '${e.key}': ShortInfo.fromJson(e.value as Map)},
        goodsPhotos: (j['goods'] as List? ?? const []).whereType<Map>().map(photoFromStore).toList(),
      );
}

/// Khoá của mặt hàng (gộp các lô cùng mã hàng).
String productKey(Product p) => p.code.isEmpty ? p.name : p.code;

enum CountStatus { todo, ok, short }

/// Một mặt hàng trên màn đếm.
class ProductCount {
  final Product product;
  final CountStatus status;
  /// Số phải nhận (cộng các lô) theo phiếu hiện tại.
  final num expected;
  /// Số đã đếm (cộng các lô) — chỉ có nghĩa khi đã đếm.
  final num counted;
  final ShortInfo? short;
  /// Kho đã sửa phiếu sau lần đếm trước: số mới khác số đã đếm → phải đếm lại.
  final String? changedNote;
  const ProductCount(this.product, this.status, this.expected, this.counted, {this.short, this.changedNote});
  String get key => productKey(product);
  num get missing => expected - counted;
}

/// Đối chiếu bản đếm với phiếu hiện tại ([ref] = số phải nhận theo dòng):
/// - dòng đã đếm mà số phải nhận không đổi → giữ;
/// - kho sửa phiếu và số mới bằng số đã đếm → giữ (thành "đủ");
/// - kho sửa phiếu và số mới khác số đã đếm → bỏ, trở về "chưa đếm" kèm câu nói rõ số mới;
/// - dòng (lô) mới xuất hiện → chưa đếm; dòng không còn trong phiếu → bỏ.
({CountDraft draft, Map<String, String> changed}) reconcile(CountDraft draft, Map<String, num> ref, {String? Function(String lineId)? unitOf}) {
  final lines = <String, LineCount>{};
  final changed = <String, String>{};
  for (final e in ref.entries) {
    final c = draft.lines[e.key];
    if (c == null) continue;
    if (c.expected == e.value) {
      lines[e.key] = c;
    } else if (c.counted == e.value) {
      lines[e.key] = LineCount(e.value, c.counted);
    } else {
      final u = unitOf?.call(e.key);
      changed[e.key] = 'Kho đã sửa phiếu còn ${_q(e.value, u)} (bạn đếm được ${_q(c.counted, u)}) — đếm lại';
    }
  }
  return (draft: draft.copyWith(lines: lines), changed: changed);
}

/// Trạng thái từng mặt hàng, theo thứ tự trên phiếu.
List<ProductCount> productCounts(List<ReqLine> lines, Map<String, num> ref, CountDraft draft, {Map<String, String> changed = const {}}) {
  return [
    for (final p in productsOf(lines)) _productCount(p, ref, draft, changed),
  ];
}

ProductCount _productCount(Product p, Map<String, num> ref, CountDraft draft, Map<String, String> changed) {
  final expected = p.lots.fold<num>(0, (a, l) => a + (ref[l.id] ?? l.qty));
  final notes = [for (final l in p.lots) if (changed[l.id] != null) changed[l.id]!];
  final counts = [for (final l in p.lots) draft.lines[l.id]];
  if (counts.any((c) => c == null)) {
    return ProductCount(p, CountStatus.todo, expected, 0, changedNote: notes.isEmpty ? null : notes.join('; '));
  }
  final counted = counts.fold<num>(0, (a, c) => a + c!.counted);
  final short = counts.any((c) => c!.short);
  return ProductCount(p, short ? CountStatus.short : CountStatus.ok, expected, counted,
      short: short ? draft.shorts[productKey(p)] : null);
}

/// Bấm "Đủ": mọi lô của mặt hàng đủ số.
CountDraft markAll(CountDraft d, Product p, Map<String, num> ref) {
  final lines = Map<String, LineCount>.from(d.lines);
  for (final l in p.lots) {
    final r = ref[l.id] ?? l.qty;
    lines[l.id] = LineCount(r, r);
  }
  final shorts = Map<String, ShortInfo>.from(d.shorts)..remove(productKey(p));
  return d.copyWith(lines: lines, shorts: shorts);
}

/// Lưu màn "Ghi hàng thiếu": số đếm được theo lô (lô không sửa = đủ) + lý do, ảnh.
CountDraft markShort(CountDraft d, Product p, Map<String, num> ref, Map<String, num> counted, ShortInfo info) {
  final lines = Map<String, LineCount>.from(d.lines);
  for (final l in p.lots) {
    final r = ref[l.id] ?? l.qty;
    lines[l.id] = LineCount(r, counted[l.id] ?? r);
  }
  return d.copyWith(lines: lines, shorts: {...d.shorts, productKey(p): info});
}

/// "Đếm lại": mặt hàng trở về chưa đếm (ảnh chỗ thiếu đã chụp giữ lại để dùng nếu vẫn thiếu).
CountDraft unmark(CountDraft d, Product p) {
  final lines = Map<String, LineCount>.from(d.lines)..removeWhere((k, _) => p.lots.any((l) => l.id == k));
  return d.copyWith(lines: lines);
}

/// Lý do gửi máy chủ của một mặt hàng thiếu.
String shortReason(ShortInfo? s) {
  if (s == null) return '';
  final n = s.note.trim();
  if (s.chip == null) return n;
  return n.isEmpty ? s.chip! : '${s.chip}: $n';
}

/// Dòng gửi máy chủ (đủ mọi dòng, mọi lô như hiện nay); dòng thiếu kèm lý do của mặt hàng.
List<Map<String, dynamic>> countLines(List<ReqLine> lines, Map<String, num> ref, CountDraft draft) {
  final reasonOf = <String, String>{};
  for (final p in productsOf(lines)) {
    final r = shortReason(draft.shorts[productKey(p)]);
    for (final l in p.lots) {
      reasonOf[l.id] = r;
    }
  }
  return [
    for (final l in lines)
      () {
        final c = draft.lines[l.id];
        final qty = c?.counted ?? ref[l.id] ?? l.qty;
        final short = c != null && c.short;
        return <String, dynamic>{
          'request_line': l.id,
          'qty': qty,
          if (short && (reasonOf[l.id] ?? '').isNotEmpty) 'reason': reasonOf[l.id],
        };
      }(),
  ];
}

/// Dòng tóm tắt phần thiếu: "Nhận thiếu 2 can ở 1 mặt hàng" (khác đơn vị thì không cộng số).
String shortSummary(List<ProductCount> ps) {
  final s = ps.where((p) => p.status == CountStatus.short).toList();
  if (s.isEmpty) return '';
  final units = s.map((p) => p.product.unit ?? '').toSet();
  if (units.length == 1) {
    final total = s.fold<num>(0, (a, p) => a + p.missing);
    return 'Nhận thiếu ${_q(total, units.first)} ở ${s.length} mặt hàng';
  }
  return 'Nhận thiếu ở ${s.length} mặt hàng';
}

String _q(num v, String? unit) {
  final n = v == v.roundToDouble() ? v.toInt().toString() : v.toString().replaceAll('.', ',');
  return (unit ?? '').isEmpty ? n : '$n $unit';
}

/// Bản đếm chỉ còn giá trị khi đơn còn ở đúng bước.
bool countStepOpen(int step, String status) => switch (step) {
      7 => status == 'hn_accepted',
      9 => status == 'awaiting_handover',
      _ => false,
    };
