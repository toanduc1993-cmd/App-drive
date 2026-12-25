// Dữ liệu từ API XECA Kho vận (kv.request.me / my_jobs / detail).

num? _num(dynamic v) => v == null ? null : (v is num ? v : num.tryParse('$v'));

class Me {
  final String username;
  final String name;
  final int? partyId;
  final bool isDriver;
  final bool isOps;
  /// 'xeca' (tài xế XECA chặng Hà Nội) và/hoặc '3pl' (tài xế đối tác).
  final List<String> driverTypes;
  /// Bản app tối thiểu (setting `xeca-khovan.app.min_version`); null = không yêu cầu.
  final String? minAppVersion;
  const Me({required this.username, required this.name, this.partyId, this.isDriver = false, this.isOps = false,
      this.driverTypes = const [], this.minAppVersion});

  String get driverTypeLabel => [
        if (driverTypes.contains('xeca')) 'Tài xế XECA',
        if (driverTypes.contains('3pl')) 'Tài xế đối tác',
      ].join(' · ');

  factory Me.fromJson(Map j) => Me(
        username: '${j['username'] ?? ''}',
        name: '${j['name'] ?? j['username'] ?? ''}',
        partyId: _num(j['party_id'])?.toInt(),
        isDriver: j['is_driver'] == true,
        isOps: j['is_ops'] == true,
        driverTypes: (j['driver_types'] as List? ?? const []).map((e) => '$e').toList(),
        minAppVersion: j['min_app_version']?.toString(),
      );
}

class Place {
  final String name;
  final String? address;
  final double? lat;
  final double? lng;
  final String? contact;
  /// Người nhận ở bưu điện (YCBS-03 gói A): tên và số riêng, dùng cho nút "Gọi người nhận".
  final String? contactName;
  final String? contactPhone;
  const Place({required this.name, this.address, this.lat, this.lng, this.contact, this.contactName, this.contactPhone});

  factory Place.fromJson(dynamic j) {
    if (j is! Map) return const Place(name: '—');
    return Place(
      name: '${j['name'] ?? '—'}',
      address: j['address']?.toString(),
      lat: _num(j['lat'])?.toDouble(),
      lng: _num(j['lng'])?.toDouble(),
      contact: j['contact']?.toString(),
      contactName: (j['contact_name'] ?? '').toString().trim().isEmpty ? null : '${j['contact_name']}',
      contactPhone: (j['contact_phone'] ?? '').toString().trim().isEmpty ? null : '${j['contact_phone']}',
    );
  }
}

/// Một việc trong "Việc của tôi".
class Job {
  final String id;
  final String code;
  final int leg;
  final String status;
  final String statusText;
  final Place pickup;
  final Place drop;
  final String? requestedDate;
  final String? pickupTime;
  final String? hnArriveTime;
  final List<String> actions;
  final List<String> myRoles;
  final num? totalWeight;
  /// Kho trung chuyển của đối tác (ADR XK-0006): tên đối tác + tên kho, để hiện "Kho tổng → Văn Minh".
  final String? hubPartner;
  final String? hubName;
  /// Chuyến xe khách tài xế đối tác chốt ở b4 (YCBS-01 §5.2).
  final String? busTrip;
  /// Tên điểm bàn giao tại bến (vd "Bến xe Nước Ngầm") — máy chủ mới gửi trong thông tin kho trung chuyển; null với máy chủ cũ.
  final String? stationName;
  /// Đợt B — trường thêm của `my_jobs` (máy chủ cũ không có → null / rỗng, thẻ đơn hiện như trước):
  /// tên mặt hàng nặng nhất, số mặt hàng (theo mã hàng), vài tên mặt hàng, giờ thao tác cuối của chính tài xế.
  final String? mainProduct;
  final int? productCount;
  final List<String> productNames;
  final String? myDoneAt;
  /// Tổng số kiện (chữ, vd "8") — chỉ khi máy chủ bật số kiện.
  final String? packsTotal;
  final String? updatedAt;
  final String? receiverTime;
  /// Đã báo thiếu ở bước 7, đang chờ kho sửa số xuất (chi tiết đơn; `my_jobs` máy chủ mới gửi `shortage_pending`).
  final bool shortagePending;
  /// Biết chắc [shortagePending] (máy chủ gửi `shortage_pending` hoặc có `meta`); false = máy chủ cũ, dùng chi tiết đã lưu.
  final bool shortageKnown;
  /// Lần kho tổng báo xuất kho (0 = chưa xuất); null = không biết (máy chủ cũ không gửi trong `my_jobs`).
  final int? shippedReportNo;

  const Job({
    required this.id, required this.code, required this.leg, required this.status, required this.statusText,
    required this.pickup, required this.drop, this.requestedDate, this.pickupTime, this.hnArriveTime,
    this.actions = const [], this.myRoles = const [], this.totalWeight, this.hubPartner, this.hubName, this.busTrip,
    this.stationName, this.mainProduct, this.productCount, this.productNames = const [], this.myDoneAt, this.packsTotal,
    this.updatedAt, this.receiverTime, this.shortagePending = false, this.shortageKnown = false, this.shippedReportNo,
  });

  factory Job.fromJson(Map j) => Job(
        id: '${j['id']}',
        code: '${j['code'] ?? ''}',
        leg: _num(j['leg'])?.toInt() ?? 1,
        status: '${j['status'] ?? ''}',
        statusText: '${j['status_text'] ?? j['status'] ?? ''}',
        pickup: Place.fromJson(j['pickup']),
        drop: Place.fromJson(j['drop_point']),
        requestedDate: j['requested_date']?.toString(),
        pickupTime: j['pickup_time']?.toString(),
        hnArriveTime: j['hn_arrive_time']?.toString(),
        actions: (j['actions'] as List? ?? const []).map((e) => '$e').toList(),
        myRoles: (j['my_roles'] as List? ?? j['roles'] as List? ?? const []).map((e) => '$e').toList(),
        totalWeight: _num(j['total_weight']),
        // my_jobs: hub = {code, name, partner}; chi tiết: hub là id, thông tin ở hub_info.
        hubPartner: _hub(j)?['partner']?.toString(),
        hubName: _hub(j)?['name']?.toString(),
        busTrip: j['bus_trip']?.toString(),
        stationName: _str(_hub(j)?['station_name']),
        mainProduct: _str(j['main_product']),
        productCount: _num(j['product_count'])?.toInt(),
        productNames: (j['product_names'] as List? ?? const []).map((e) => '$e').where((e) => e.trim().isNotEmpty).toList(),
        myDoneAt: _str(j['my_done_at']),
        packsTotal: _str(j['packs_total']),
        updatedAt: _str(j['updated_at']),
        receiverTime: _str(j['receiver_time']),
        shortagePending: j['shortage_pending'] == true || _shortagePending(j),
        shortageKnown: j.containsKey('shortage_pending') || j['meta'] is Map,
        shippedReportNo: j.containsKey('shipped_report_no') ? (_num(j['shipped_report_no'])?.toInt() ?? 0) : null,
      );

  static String? _str(dynamic v) => v == null || '$v'.trim().isEmpty ? null : '$v';

  /// Cùng điều kiện với máy chủ (lib/shortage.js pending): có báo thiếu, chưa bị từ chối, ứng với lần báo xuất kho hiện tại.
  static bool _shortagePending(Map j) {
    final meta = j['meta'];
    if (meta is! Map || meta['shortage'] is! Map) return false;
    final sh = meta['shortage'] as Map;
    return sh['declined_at'] == null && _num(sh['report_no']) == (_num(j['shipped_report_no']) ?? 0);
  }

  bool get isLeg1 => leg == 1;
  bool get iAmXeca => myRoles.contains('drv_hn');
  bool get iAmPartner => myRoles.contains('drv_sn');

  static Map? _hub(Map j) => j['hub'] is Map ? j['hub'] as Map : (j['hub_info'] is Map ? j['hub_info'] as Map : null);

  String get _hubLabel => (hubPartner ?? '').isNotEmpty ? hubPartner! : 'Kho trung chuyển';
  String get legLabel => leg == 1 ? 'Kho tổng → $_hubLabel' : '$_hubLabel → Bưu điện';
}

class ReqLine {
  final String id;
  final String productCode;
  final String productName;
  final String? unit;
  final num qty;
  final num? weight;
  final String? lot;
  final String? expiredDate;
  const ReqLine({required this.id, required this.productCode, required this.productName, this.unit,
      required this.qty, this.weight, this.lot, this.expiredDate});

  factory ReqLine.fromJson(Map j) => ReqLine(
        id: '${j['id']}',
        productCode: '${j['product_code'] ?? ''}',
        productName: '${j['product_name'] ?? ''}',
        unit: j['unit']?.toString(),
        qty: _num(j['qty']) ?? 0,
        weight: _num(j['weight']),
        lot: j['lot']?.toString(),
        expiredDate: j['expired_date']?.toString(),
      );
}

class Photo {
  final String url;
  final String kind; // goods | receipt | tokhai | damage | other
  /// Ảnh chụp khi chưa tải lên được (ngoại tuyến, SPEC §4.8): [url] rỗng, tải lên khi đồng bộ.
  final String? localPath;
  /// Thời điểm chụp và toạ độ lúc chụp (YCBS-01 §12.4).
  final DateTime? takenAt;
  final double? lat;
  final double? lng;
  const Photo(this.url, this.kind, {this.localPath, this.takenAt, this.lat, this.lng});
  bool get isLocal => url.isEmpty && localPath != null;
  factory Photo.fromJson(dynamic j) => j is Map
      ? Photo('${j['url']}', '${j['kind'] ?? 'other'}',
          takenAt: DateTime.tryParse('${j['taken_at'] ?? ''}'), lat: _num(j['lat'])?.toDouble(), lng: _num(j['lng'])?.toDouble())
      : Photo('$j', 'other');
  /// Phần thông tin chụp (gửi kèm url, hoặc lưu kèm ảnh chờ trong hàng đợi).
  Map<String, dynamic> meta() => {
        if (takenAt != null) 'taken_at': takenAt!.toUtc().toIso8601String(),
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      };
  Map<String, dynamic> toJson() => {'url': url, 'kind': kind, ...meta()};
}

class CheckpointLine {
  final String requestLine;
  final num qty;
  final String? reason;
  final String? lot;
  const CheckpointLine({required this.requestLine, required this.qty, this.reason, this.lot});
  factory CheckpointLine.fromJson(Map j) => CheckpointLine(
      requestLine: '${j['request_line']}', qty: _num(j['qty']) ?? 0, reason: j['reason']?.toString(), lot: j['lot']?.toString());
}

class Checkpoint {
  final int step;
  final String action;
  final String? toStatus;
  final String actor;
  final String? time;
  final bool lateSync;
  final String? reason;
  final String? confirmBy;
  final List<Photo> photos;
  final List<CheckpointLine> lines;
  const Checkpoint({required this.step, required this.action, this.toStatus, required this.actor, this.time,
      this.lateSync = false, this.reason, this.confirmBy, this.photos = const [], this.lines = const []});

  factory Checkpoint.fromJson(Map j) => Checkpoint(
        step: _num(j['step'])?.toInt() ?? 0,
        action: '${j['action'] ?? ''}',
        toStatus: j['to_status']?.toString(),
        actor: '${j['actor'] ?? ''}',
        time: (j['client_time'] ?? j['server_time'])?.toString(),
        lateSync: j['late_sync'] == true,
        reason: j['reason']?.toString(),
        confirmBy: j['confirm_by']?.toString(),
        photos: (j['photos'] as List? ?? const []).map(Photo.fromJson).toList(),
        lines: (j['lines'] as List? ?? const []).whereType<Map>().map(CheckpointLine.fromJson).toList(),
      );
}

/// Người của đối tác nhận hàng tại bến (YCBS-01 §5.4) — không phải hồ sơ tài xế đối tác. SĐT chỉ có với tài xế XECA được giao.
class Counterpart {
  final String? name;
  final String? phone;
  final String? time;
  final String? note;
  final DateTime? changedAt;
  const Counterpart({this.name, this.phone, this.time, this.note, this.changedAt});
  bool get isEmpty => (name ?? '').isEmpty && (phone ?? '').isEmpty;
  static Counterpart? fromJson(dynamic j) => j is Map
      ? Counterpart(name: j['name']?.toString(), phone: j['phone']?.toString(), time: j['time']?.toString(),
          note: j['note']?.toString(), changedAt: DateTime.tryParse('${j['changed_at'] ?? ''}'))
      : null;
}

/// Chứng từ (SPEC-ycbs01 T3): tờ khai (KV1), phiếu xuất kho PX (KV2), biên bản chênh lệch.
class KvDocument {
  final String kind; // tokhai | px | bbcl
  final String no;
  final String status;
  final int? step;
  const KvDocument({required this.kind, required this.no, required this.status, this.step});
  factory KvDocument.fromJson(Map j) =>
      KvDocument(kind: '${j['kind']}', no: '${j['no'] ?? ''}', status: '${j['status'] ?? ''}', step: _num(j['step'])?.toInt());
}

class RequestDetail {
  final Job job;
  final int version;
  /// b8 — mã bàn giao (chỉ tài xế XECA nhận; dẫn xuất từ số tờ khai, hiện được khi ngoại tuyến — T4).
  final String? handoverCode;
  /// b9 — bản băm `sha256("<mã>|<request_id>")` cho tài xế đối tác kiểm mã khi ngoại tuyến.
  final String? handoverHash;
  final List<ReqLine> lines;
  final List<Checkpoint> checkpoints;
  final List<String> driverActions;
  final Counterpart? counterpart;
  final List<KvDocument> documents;
  const RequestDetail({required this.job, required this.version, this.handoverCode, this.handoverHash, required this.lines,
      required this.checkpoints, required this.driverActions, this.counterpart, this.documents = const []});

  factory RequestDetail.fromJson(Map j) {
    final req = Map<String, dynamic>.from(j['request'] as Map);
    req['roles'] = j['roles'];
    // Đợt B: nút của đơn ở chi tiết = driver_actions (để dùng chung cách chọn việc chính với thẻ đơn).
    req['actions'] = j['driver_actions'] ?? const [];
    if (j['hub'] is Map) req['hub_info'] = j['hub'];
    final meta = req['meta'] is Map ? req['meta'] as Map : const {};
    final metaHandover = meta['handover'] is Map ? meta['handover'] as Map : const {};
    final handover = j['handover'] is Map ? j['handover'] as Map : const {};
    return RequestDetail(
      job: Job.fromJson(req),
      version: _num(req['version'])?.toInt() ?? 0,
      handoverCode: (handover['code'] ?? metaHandover['code'])?.toString(),
      handoverHash: handover['hash']?.toString(),
      lines: (j['lines'] as List? ?? const []).whereType<Map>().map(ReqLine.fromJson).toList(),
      checkpoints: (j['checkpoints'] as List? ?? const []).whereType<Map>().map(Checkpoint.fromJson).toList(),
      driverActions: (j['driver_actions'] as List? ?? const []).map((e) => '$e').toList(),
      counterpart: Counterpart.fromJson(j['counterpart']),
      documents: (j['documents'] as List? ?? const []).whereType<Map>().map(KvDocument.fromJson).toList(),
    );
  }

  /// Chứng từ đang hiệu lực theo loại (bỏ bản đã huỷ); [step] lọc biên bản theo bước.
  KvDocument? doc(String kind, {int? step}) {
    for (final d in documents.reversed) {
      if (d.kind == kind && d.status != 'cancelled' && (step == null || d.step == step)) return d;
    }
    return null;
  }

  /// Số thực tế ghi ở mốc [step] gần nhất: request_line -> qty. Rỗng nếu chưa có.
  Map<String, num> qtyAtStep(int step) {
    final cps = checkpoints.where((c) => c.step == step && c.lines.isNotEmpty).toList();
    if (cps.isEmpty) return const {};
    return {for (final l in cps.last.lines) l.requestLine: l.qty};
  }
}
