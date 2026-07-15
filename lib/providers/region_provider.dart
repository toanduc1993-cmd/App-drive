import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/region.dart';
import '../services/member_api.dart';
import 'providers.dart';
import 'session_provider.dart';

class RegionState {
  final List<Region> regions;
  final Region? current;
  final bool loading;
  const RegionState({this.regions = const [], this.current, this.loading = false});

  RegionState copyWith({List<Region>? regions, Region? current, bool? loading}) =>
      RegionState(regions: regions ?? this.regions, current: current ?? this.current, loading: loading ?? this.loading);
}

/// Khu vực đang chọn (chi phối catalog/giá/giỏ toàn app — ACC-09).
class RegionController extends StateNotifier<RegionState> {
  RegionController(this._ref) : super(const RegionState()) {
    _seedFromProfile();
  }
  final Ref _ref;
  MemberApi get _api => _ref.read(memberApiProvider);

  /// Lấy khu vực từ profile đã có (tránh gọi lại API khi vừa đăng nhập).
  void _seedFromProfile() {
    final p = _ref.read(sessionProvider).profile;
    if (p != null) state = RegionState(regions: p.regions, current: p.currentRegion);
  }

  Future<void> load() async {
    state = state.copyWith(loading: true);
    final r = await _api.regions();
    state = RegionState(regions: r.regions, current: r.current, loading: false);
  }

  /// Đổi khu vực → BE lưu current_region_id; UI đọc lại catalog/giỏ theo khu vực mới.
  Future<void> select(int regionId) async {
    final current = await _api.setRegion(regionId);
    state = state.copyWith(current: current);
  }
}

final regionProvider = StateNotifierProvider<RegionController, RegionState>(
  (ref) => RegionController(ref),
);
