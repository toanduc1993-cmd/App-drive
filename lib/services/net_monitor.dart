import 'package:flutter/foundation.dart';

/// Trạng thái mạng theo URD 8.1 — đo bằng kết quả gọi server, không dùng package theo dõi kết nối.
enum NetStatus { online, weak, offline }

/// - Trực tuyến: yêu cầu gần nhất có phản hồi trong 10 giây.
/// - Mạng yếu: quá 10 giây không phản hồi, hoặc lỗi 2 lần liên tiếp.
/// - Ngoại tuyến: lỗi kết nối, hoặc mạng yếu kéo dài quá 60 giây.
class NetMonitor extends ChangeNotifier {
  NetMonitor({DateTime Function()? clock}) : _now = clock ?? DateTime.now;
  static final NetMonitor instance = NetMonitor();

  static const slow = Duration(seconds: 10);
  static const weakToOffline = Duration(seconds: 60);

  final DateTime Function() _now;
  NetStatus _raw = NetStatus.online;
  int _failures = 0;
  DateTime? _weakSince;
  NetStatus _published = NetStatus.online;

  NetStatus get status {
    if (_raw == NetStatus.weak && _weakSince != null && _now().difference(_weakSince!) > weakToOffline) {
      return NetStatus.offline;
    }
    return _raw;
  }

  bool get isOnline => status == NetStatus.online;

  void success(Duration took) {
    if (took > slow) {
      _setWeak();
    } else {
      _failures = 0;
      _weakSince = null;
      _raw = NetStatus.online;
    }
    _publish();
  }

  /// [noConnection]: thiết bị báo không có kết nối (SocketException...) → ngoại tuyến ngay.
  void failure({bool noConnection = false}) {
    _failures++;
    if (noConnection) {
      _raw = NetStatus.offline;
    } else if (_failures >= 2) {
      _setWeak();
    }
    _publish();
  }

  void timeout() {
    _failures++;
    _setWeak();
    _publish();
  }

  /// Gọi định kỳ để chuyển mạng yếu kéo dài → ngoại tuyến.
  void tick() => _publish();

  void _setWeak() {
    if (_raw != NetStatus.weak) _weakSince = _now();
    if (_raw != NetStatus.offline) _raw = NetStatus.weak;
  }

  void _publish() {
    final s = status;
    if (s != _published) {
      _published = s;
      notifyListeners();
    }
  }
}
