import 'app_info.dart';
import 'member_api.dart';

/// Kết quả kiểm tra phiên bản. [blocked] = phải chặn dùng app, buộc cập nhật.
class VersionCheck {
  final bool blocked;
  final int currentBuild;
  final int minBuild;
  final String latestVersion;
  final String updateUrl;
  final String message;

  const VersionCheck({
    required this.blocked,
    this.currentBuild = 0,
    this.minBuild = 0,
    this.latestVersion = '',
    this.updateUrl = '',
    this.message = '',
  });

  static const VersionCheck ok = VersionCheck(blocked: false);
}

/// Cổng kiểm soát phiên bản (chặn bản pilot cũ khi đã phát hành bản mới).
///
/// So theo BUILD NUMBER (phần `+N` của pubspec version) — số nguyên tăng dần.
/// FAIL-OPEN: lỗi mạng / server chưa cấu hình → KHÔNG chặn, để sự cố hạ tầng không
/// khoá toàn bộ người dùng khỏi app.
class VersionGate {
  const VersionGate(this._api);
  final MemberApi _api;

  Future<VersionCheck> check() async {
    try {
      await AppInfo.load(); // idempotent — đảm bảo đã có build kể cả khi gọi sớm
      final build = AppInfo.build;
      final data = await _api.appVersion(build: build);
      final minBuild = (data['min_build'] as num?)?.toInt() ?? 0;
      // Server đã kết luận `force`; vẫn tự so lại phòng khi server chưa nhận `build`.
      final forced = data['force'] == true || (minBuild > 0 && build > 0 && build < minBuild);
      if (!forced) return VersionCheck.ok;
      return VersionCheck(
        blocked: true,
        currentBuild: build,
        minBuild: minBuild,
        latestVersion: (data['latest_version'] ?? '').toString(),
        updateUrl: (data['update_url'] ?? '').toString(),
        message: (data['message'] ?? '').toString(),
      );
    } catch (_) {
      return VersionCheck.ok; // fail-open
    }
  }
}
