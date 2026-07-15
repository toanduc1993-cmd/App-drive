class Region {
  final int id;
  final String code;
  final String name;

  const Region({required this.id, required this.code, required this.name});

  factory Region.fromJson(Map<String, dynamic> j) => Region(
        id: (j['id'] as num).toInt(),
        code: (j['code'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
      );
}
