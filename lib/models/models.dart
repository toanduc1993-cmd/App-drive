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
  const Me({required this.username, required this.name, this.partyId, this.isDriver = false, this.isOps = false,
      this.driverTypes = const []});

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
      );
}

class Place {
  final String name;
  final String? address;
  final double? lat;
  final double? lng;
  final String? contact;
  const Place({required this.name, this.address, this.lat, this.lng, this.contact});

  factory Place.fromJson(dynamic j) {
    if (j is! Map) return const Place(name: '—');
    return Place(
      name: '${j['name'] ?? '—'}',
      address: j['address']?.toString(),
      lat: _num(j['lat'])?.toDouble(),
      lng: _num(j['lng'])?.toDouble(),
      contact: j['contact']?.toString(),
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

  const Job({
    required this.id, required this.code, required this.leg, required this.status, required this.statusText,
    required this.pickup, required this.drop, this.requestedDate, this.pickupTime, this.hnArriveTime,
    this.actions = const [], this.myRoles = const [], this.totalWeight, this.hubPartner, this.hubName,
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
      );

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
  final String kind; // goods | receipt | damage | other
  /// Ảnh chụp khi chưa tải lên được (ngoại tuyến, SPEC §4.8): [url] rỗng, tải lên khi đồng bộ.
  final String? localPath;
  const Photo(this.url, this.kind, {this.localPath});
  bool get isLocal => url.isEmpty && localPath != null;
  factory Photo.fromJson(dynamic j) => j is Map ? Photo('${j['url']}', '${j['kind'] ?? 'other'}') : Photo('$j', 'other');
  Map<String, dynamic> toJson() => {'url': url, 'kind': kind};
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

class RequestDetail {
  final Job job;
  final int version;
  final String? handoverCode;
  final List<ReqLine> lines;
  final List<Checkpoint> checkpoints;
  final List<String> driverActions;
  const RequestDetail({required this.job, required this.version, this.handoverCode, required this.lines,
      required this.checkpoints, required this.driverActions});

  factory RequestDetail.fromJson(Map j) {
    final req = Map<String, dynamic>.from(j['request'] as Map);
    req['roles'] = j['roles'];
    if (j['hub'] is Map) req['hub_info'] = j['hub'];
    final meta = req['meta'] is Map ? req['meta'] as Map : const {};
    final handover = meta['handover'] is Map ? meta['handover'] as Map : const {};
    return RequestDetail(
      job: Job.fromJson(req),
      version: _num(req['version'])?.toInt() ?? 0,
      handoverCode: handover['code']?.toString(),
      lines: (j['lines'] as List? ?? const []).whereType<Map>().map(ReqLine.fromJson).toList(),
      checkpoints: (j['checkpoints'] as List? ?? const []).whereType<Map>().map(Checkpoint.fromJson).toList(),
      driverActions: (j['driver_actions'] as List? ?? const []).map((e) => '$e').toList(),
    );
  }

  /// Số thực tế ghi ở mốc [step] gần nhất: request_line -> qty. Rỗng nếu chưa có.
  Map<String, num> qtyAtStep(int step) {
    final cps = checkpoints.where((c) => c.step == step && c.lines.isNotEmpty).toList();
    if (cps.isEmpty) return const {};
    return {for (final l in cps.last.lines) l.requestLine: l.qty};
  }
}
