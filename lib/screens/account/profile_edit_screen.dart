import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';
import '../../providers/session_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';
import 'address_list_screen.dart';

/// ACC-07 — Quản lý hồ sơ: địa chỉ giao hàng, người liên hệ, tên hóa đơn.
class ProfileEditScreen extends ConsumerStatefulWidget {
  const ProfileEditScreen({super.key});

  @override
  ConsumerState<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends ConsumerState<ProfileEditScreen> {
  late final TextEditingController _contact;
  late final TextEditingController _billing;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _contact = TextEditingController();
    _billing = TextEditingController();
  }

  @override
  void dispose() {
    _contact.dispose();
    _billing.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _loading = true);
    try {
      await ref.read(memberApiProvider).updateProfile(
            contactNumber: _contact.text.trim().isEmpty ? null : _contact.text.trim(),
            billingName: _billing.text.trim().isEmpty ? null : _billing.text.trim(),
          );
      await ref.read(sessionProvider.notifier).refreshProfile();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã cập nhật hồ sơ')));
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppColors.red));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          const SubHeader(title: 'Hồ sơ giao hàng'),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AppCard(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AddressListScreen())),
                  child: Row(
                    children: [
                      const IconTile(icon: Icons.location_on_outlined, color: AppColors.brand, bg: AppColors.tintBlue, size: 42, iconSize: 22),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Sổ địa chỉ giao hàng', style: AppTheme.manrope(size: 16, weight: FontWeight.w700)),
                            Text('Thêm / sửa / xóa địa chỉ giao', style: AppTheme.manrope(size: 13, color: AppColors.muted)),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: Color(0xFFB8C2CF)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AppCard(
                  child: Column(
                    children: [
                      _field(_contact, 'Người liên hệ / SĐT'),
                      const SizedBox(height: 14),
                      _field(_billing, 'Tên xuất hóa đơn'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text('Để trống trường nào thì giữ nguyên giá trị cũ.', style: AppTheme.manrope(size: 13, color: AppColors.muted)),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _loading ? null : _save,
                  child: _loading
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Text('Lưu thay đổi'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(TextEditingController c, String label, {int maxLines = 1}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTheme.manrope(size: 14, weight: FontWeight.w600, color: AppColors.inkSoft)),
        const SizedBox(height: 6),
        TextField(controller: c, maxLines: maxLines, style: AppTheme.manrope(size: 16)),
      ],
    );
  }
}
