import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';

/// §4.12 — Trung tâm hỗ trợ: hotline / Zalo + FAQ.
class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key});

  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  late Future<(Map<String, dynamic>, List<Map<String, dynamic>>)> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<(Map<String, dynamic>, List<Map<String, dynamic>>)> _load() async {
    final api = ref.read(memberApiProvider);
    final contacts = await api.contacts();
    List<Map<String, dynamic>> faq = const [];
    try {
      faq = await api.faq();
    } catch (_) {}
    return (contacts, faq);
  }

  Future<void> _dial(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone.replaceAll(' ', ''));
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          const SubHeader(title: 'Trung tâm hỗ trợ'),
          Expanded(
            child: FutureBuilder<(Map<String, dynamic>, List<Map<String, dynamic>>)>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
                final contacts = snap.data?.$1 ?? const {};
                final faq = snap.data?.$2 ?? const [];
                final hotline = (contacts['hotline'] ?? '').toString();
                final zalo = (contacts['zalo_oa'] ?? '').toString();
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    AppCard(
                      child: Column(
                        children: [
                          if (hotline.isNotEmpty)
                            _contactRow(Icons.phone_rounded, AppColors.green, AppColors.tintGreen, 'Gọi hotline', hotline, () => _dial(hotline)),
                          if (hotline.isNotEmpty && zalo.isNotEmpty) const Divider(height: 1, color: Color(0xFFF1F4F9)),
                          if (zalo.isNotEmpty)
                            _contactRow(Icons.chat_bubble_rounded, AppColors.brand, AppColors.tintBlue, 'Zalo OA', zalo, () => _open(zalo)),
                          if (hotline.isEmpty && zalo.isEmpty)
                            Padding(padding: const EdgeInsets.all(8), child: Text('Chưa cấu hình hotline/Zalo', style: AppTheme.manrope(color: AppColors.muted))),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text('Câu hỏi thường gặp', style: AppTheme.sora(size: 17, weight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    if (faq.isEmpty)
                      AppCard(child: Text('Chưa có nội dung FAQ', style: AppTheme.manrope(color: AppColors.muted)))
                    else
                      ...faq.map((f) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: AppCard(
                              padding: EdgeInsets.zero,
                              child: Theme(
                                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                                child: ExpansionTile(
                                  tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                                  title: Text((f['q'] ?? f['question'] ?? f['title'] ?? '').toString(),
                                      style: AppTheme.manrope(size: 15, weight: FontWeight.w700)),
                                  children: [
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text((f['a'] ?? f['answer'] ?? f['content'] ?? '').toString(),
                                          style: AppTheme.manrope(size: 14, color: AppColors.secondary, height: 1.4)),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _contactRow(IconData icon, Color c, Color bg, String label, String value, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            IconTile(icon: icon, color: c, bg: bg),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppTheme.manrope(size: 15, weight: FontWeight.w600)),
                  Text(value, style: AppTheme.manrope(size: 14, color: AppColors.muted)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Color(0xFFB8C2CF)),
          ],
        ),
      ),
    );
  }

  Future<void> _open(String s) async {
    final uri = Uri.tryParse(s.startsWith('http') ? s : 'https://$s');
    if (uri != null && await canLaunchUrl(uri)) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
