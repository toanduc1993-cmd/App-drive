import 'region.dart';

class MemberGroup {
  final int id;
  final String code;
  final String label;
  const MemberGroup({required this.id, required this.code, required this.label});
  factory MemberGroup.fromJson(Map<String, dynamic> j) => MemberGroup(
        id: (j['id'] as num?)?.toInt() ?? 0,
        code: (j['code'] ?? '').toString(),
        label: (j['label'] ?? '').toString(),
      );
}

class MemberProfile {
  final String name;
  final String mobile;
  final String customerCode;
  final String customerName;
  final MemberGroup? group;
  final List<Region> regions;
  final Region? currentRegion;
  final bool mustChangePassword;

  const MemberProfile({
    required this.name,
    required this.mobile,
    required this.customerCode,
    required this.customerName,
    this.group,
    this.regions = const [],
    this.currentRegion,
    this.mustChangePassword = false,
  });

  factory MemberProfile.fromJson(Map<String, dynamic> j) {
    final customer = (j['customer'] as Map?)?.cast<String, dynamic>() ?? const {};
    final regionsRaw = (j['regions'] as List?) ?? const [];
    final current = (j['current_region'] as Map?)?.cast<String, dynamic>();
    final group = (j['group'] as Map?)?.cast<String, dynamic>();
    return MemberProfile(
      name: (j['name'] ?? '').toString(),
      mobile: (j['mobile'] ?? '').toString(),
      customerCode: (customer['code'] ?? '').toString(),
      customerName: (customer['name'] ?? '').toString(),
      group: group != null ? MemberGroup.fromJson(group) : null,
      regions: regionsRaw.map((e) => Region.fromJson((e as Map).cast<String, dynamic>())).toList(),
      currentRegion: current != null ? Region.fromJson(current) : null,
      mustChangePassword: j['must_change_password'] == true,
    );
  }
}
