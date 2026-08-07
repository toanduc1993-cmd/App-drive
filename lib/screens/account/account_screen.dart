import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/app_config.dart';
import '../../providers/banner_provider.dart';
import '../../providers/providers.dart';
import '../../providers/region_provider.dart';
import '../../providers/session_provider.dart';
import '../../services/app_info.dart';
import '../../services/biometric_service.dart';
import '../../services/token_storage.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/ui_kit.dart';
import '../debt/debt_screen.dart';
import '../login/login_screen.dart';
import '../notifications/notifications_screen.dart';
import '../promotions/promotions_screen.dart';
import '../support/support_screen.dart';
import '../wallet/wallet_screen.dart';
import 'change_password_screen.dart';
import 'profile_edit_screen.dart';

/// ACC-06/07 — Hồ sơ + cài đặt. Nối các màn: công nợ, ví điểm, thông báo, hỗ trợ...
class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  num? _debt;
  String? _tier;
  bool _bioAvailable = false;
  bool _bioEnabled = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = ref.read(memberApiProvider);
    try {
      final fin = await api.financeSummary();
      final lia = (fin['liabilities'] as Map?)?.cast<String, dynamic>();
      if (mounted) setState(() => _debt = (lia?['amount'] as num?) ?? (lia?['liabilities'] as num?) ?? (lia?['total'] as num?));
    } catch (_) {}
    try {
      final t = await api.tier();
      if (mounted) setState(() => _tier = (t?['tier_name'] ?? t?['tier_code'])?.toString());
    } catch (_) {}
    final avail = await BiometricService().isAvailable();
    final enabled = await TokenStorage.isBiometricEnabled();
    if (mounted) {
      setState(() {
        _bioAvailable = avail;
        _bioEnabled = enabled;
      });
    }
  }

  void _push(Widget s) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => s));
  void _soon() => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tính năng đang được phát triển')));

  Future<void> _toggleBio(bool v) async {
    if (v && !_bioAvailable) {
      _soon();
      return;
    }
    await TokenStorage.setBiometricEnabled(v);
    setState(() => _bioEnabled = v);
  }

  Future<void> _logout() async {
    await ref.read(sessionProvider.notifier).logout();
    if (mounted) Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (r) => false);
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(sessionProvider).profile;
    final region = ref.watch(regionProvider).current;
    final headerBg = ref.watch(headerBannerProvider); // ảnh nền dùng chung với Trang chủ
    final name = profile?.customerName.isNotEmpty == true ? profile!.customerName : (profile?.name ?? 'Thành viên');
    final sub = [profile?.customerCode, profile?.group?.label].where((e) => e != null && e.isNotEmpty).join(' · ');

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          GradientHeader(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 44),
            backgroundImageUrl: headerBg?.imageUrl,
            blurSigma: headerBg?.blurSigma,
            overlayOpacity: headerBg?.overlayOpacity,
            child: Row(
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(18)),
                  alignment: Alignment.center,
                  child: Text(_initials(name), style: AppTheme.sora(size: 22, weight: FontWeight.w800, color: Colors.white)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.sora(size: 20, weight: FontWeight.w800, color: Colors.white)),
                      if (sub.isNotEmpty) Text(sub, style: AppTheme.manrope(size: 14, color: Colors.white70)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -28),
            child: Column(
              children: [
                _card([
                  _row(Icons.location_on_outlined, AppColors.brand, AppColors.tintBlue, 'Khu vực đang xem', trailingText: region?.name),
                  _divider(),
                  _row(Icons.home_outlined, AppColors.amber, AppColors.tintAmber, 'Hồ sơ giao hàng', onTap: () => _push(const ProfileEditScreen())),
                  _divider(),
                  _row(Icons.account_balance_wallet_outlined, AppColors.red, AppColors.tintRed, 'Công nợ hiện tại',
                      trailingText: _debt != null ? formatVnd(_debt) : null, onTap: () => _push(const DebtScreen())),
                ]),
                const SizedBox(height: 14),
                _card([
                  _row(Icons.stars_rounded, AppColors.purple, AppColors.tintPurple, 'Ví điểm', onTap: () => _push(const WalletScreen())),
                  _divider(),
                  _row(Icons.workspace_premium_outlined, AppColors.amber, AppColors.tintAmber, 'Hạng thành viên', trailingText: _tier ?? '—', onTap: () => _push(const WalletScreen())),
                  _divider(),
                  _row(Icons.local_offer_outlined, AppColors.red, AppColors.tintRed, 'Khuyến mãi', onTap: () => _push(const PromotionsScreen())),
                  _divider(),
                  _row(Icons.notifications_outlined, AppColors.brand, AppColors.tintBlue, 'Thông báo', onTap: () => _push(const NotificationsScreen())),
                ]),
                const SizedBox(height: 14),
                _card([
                  _row(Icons.lock_outline_rounded, AppColors.brand, AppColors.tintBlue, 'Đổi mật khẩu', onTap: () => _push(const ChangePasswordScreen())),
                  _divider(),
                  _bioRow(),
                  _divider(),
                  _row(Icons.help_outline_rounded, AppColors.secondary, AppColors.tintGrey, 'Trung tâm hỗ trợ', onTap: () => _push(const SupportScreen())),
                ]),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: AppCard(onTap: _logout, child: Center(child: Text('Đăng xuất', style: AppTheme.manrope(size: 16, weight: FontWeight.w700, color: AppColors.red)))),
                ),
                const SizedBox(height: 16),
                Text(
                  AppInfo.label.isEmpty ? 'BTNET' : 'BTNET · Phiên bản ${AppInfo.label}',
                  style: AppTheme.manrope(size: 13, color: AppColors.muted),
                ),
                // Bản không phải prod: hiện môi trường + backend đang kết nối.
                if (!AppConfig.instance.isProd)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      AppConfig.instance.environmentBadge,
                      textAlign: TextAlign.center,
                      style: AppTheme.manrope(size: 12, weight: FontWeight.w700, color: AppColors.amber),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(List<Widget> children) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: AppCard(radius: 18, padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(children: children)),
      );

  Widget _row(IconData icon, Color color, Color bg, String title, {String? trailingText, VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            IconTile(icon: icon, color: color, bg: bg, size: 40, iconSize: 21),
            const SizedBox(width: 13),
            Expanded(child: Text(title, style: AppTheme.manrope(size: 16, weight: FontWeight.w600))),
            if (trailingText != null) Text(trailingText, style: AppTheme.manrope(size: 15, weight: FontWeight.w700, color: AppColors.brand)),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right, size: 20, color: Color(0xFFB8C2CF)),
          ],
        ),
      ),
    );
  }

  Widget _bioRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const IconTile(icon: Icons.fingerprint_rounded, color: AppColors.green, bg: AppColors.tintGreen, size: 40, iconSize: 21),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Mở khóa bằng sinh trắc học', style: AppTheme.manrope(size: 16, weight: FontWeight.w600)),
                if (!_bioAvailable) Text('Thiết bị chưa hỗ trợ / chưa đăng ký', style: AppTheme.manrope(size: 12, color: AppColors.muted)),
              ],
            ),
          ),
          Switch(value: _bioEnabled, onChanged: _toggleBio),
        ],
      ),
    );
  }

  Widget _divider() => const Divider(height: 1, color: Color(0xFFF1F4F9));

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (parts.isEmpty) return 'BT';
    if (parts.length == 1) return parts.first.substring(0, parts.first.length.clamp(0, 2)).toUpperCase();
    return (parts[parts.length - 2][0] + parts.last[0]).toUpperCase();
  }
}
