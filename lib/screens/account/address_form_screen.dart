import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/member_address.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';

/// ACC §4.6 — Form thêm/sửa địa chỉ giao: chọn Tỉnh → Xã (res_address_entity) + địa chỉ chi tiết.
class AddressFormScreen extends ConsumerStatefulWidget {
  const AddressFormScreen({super.key, this.address});
  final MemberAddress? address; // null = thêm mới

  @override
  ConsumerState<AddressFormScreen> createState() => _AddressFormScreenState();
}

class _AddressFormScreenState extends ConsumerState<AddressFormScreen> {
  final _line1 = TextEditingController();
  final _label = TextEditingController();
  final _contactName = TextEditingController();
  final _contactNumber = TextEditingController();

  List<Map<String, dynamic>> _provinces = [];
  List<Map<String, dynamic>> _wards = [];
  int? _provinceId;
  int? _wardId;
  bool _isDefault = false;

  bool _loadingProvinces = true;
  bool _loadingWards = false;
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.address != null;

  @override
  void initState() {
    super.initState();
    final a = widget.address;
    if (a != null) {
      _line1.text = a.line1;
      _label.text = a.label;
      _contactName.text = a.contactName;
      _contactNumber.text = a.contactNumber;
      _provinceId = a.provinceId;
      _wardId = a.wardId;
      _isDefault = a.isDefault;
    }
    _loadProvinces();
  }

  @override
  void dispose() {
    _line1.dispose();
    _label.dispose();
    _contactName.dispose();
    _contactNumber.dispose();
    super.dispose();
  }

  Future<void> _loadProvinces() async {
    try {
      final list = await ref.read(memberApiProvider).addressProvinces();
      if (!mounted) return;
      setState(() {
        _provinces = list;
        _loadingProvinces = false;
      });
      if (_provinceId != null) _loadWards(_provinceId!, keepWard: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingProvinces = false;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _loadWards(int provinceId, {bool keepWard = false}) async {
    setState(() {
      _loadingWards = true;
      _wards = [];
      if (!keepWard) _wardId = null;
    });
    try {
      final list = await ref.read(memberApiProvider).addressWards(provinceId);
      if (mounted) {
        setState(() {
          _wards = list;
          _loadingWards = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingWards = false;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _save() async {
    if (_wardId == null) {
      setState(() => _error = 'Vui lòng chọn Tỉnh/Thành và Phường/Xã');
      return;
    }
    if (_line1.text.trim().isEmpty) {
      setState(() => _error = 'Vui lòng nhập địa chỉ chi tiết');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final api = ref.read(memberApiProvider);
      if (_isEdit) {
        await api.addressUpdate(
          id: widget.address!.id,
          wardId: _wardId,
          line1: _line1.text.trim(),
          label: _label.text.trim(),
          contactName: _contactName.text.trim(),
          contactNumber: _contactNumber.text.trim(),
          isDefault: _isDefault,
        );
      } else {
        await api.addressCreate(
          wardId: _wardId!,
          line1: _line1.text.trim(),
          label: _label.text.trim().isEmpty ? null : _label.text.trim(),
          contactName: _contactName.text.trim().isEmpty ? null : _contactName.text.trim(),
          contactNumber: _contactNumber.text.trim().isEmpty ? null : _contactNumber.text.trim(),
          isDefault: _isDefault,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          SubHeader(title: _isEdit ? 'Sửa địa chỉ' : 'Thêm địa chỉ'),
          Expanded(
            child: _loadingProvinces
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _label2('Tỉnh / Thành phố'),
                      _dropdown(
                        value: _provinceId,
                        items: _provinces,
                        hint: 'Chọn tỉnh/thành',
                        onChanged: (v) {
                          setState(() => _provinceId = v);
                          if (v != null) _loadWards(v);
                        },
                      ),
                      const SizedBox(height: 16),
                      _label2('Phường / Xã'),
                      _loadingWards
                          ? const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: LinearProgressIndicator())
                          : _dropdown(
                              value: _wardId,
                              items: _wards,
                              hint: _provinceId == null ? 'Chọn tỉnh/thành trước' : 'Chọn phường/xã',
                              onChanged: _provinceId == null ? null : (v) => setState(() => _wardId = v),
                            ),
                      const SizedBox(height: 16),
                      _label2('Địa chỉ chi tiết'),
                      TextField(
                        controller: _line1,
                        style: AppTheme.manrope(size: 16),
                        decoration: const InputDecoration(hintText: 'Số nhà, tên đường, thôn/ấp...'),
                      ),
                      const SizedBox(height: 16),
                      // Người nhận gắn theo TỪNG địa chỉ — lúc đặt hàng lấy đúng người của điểm giao này.
                      _label2('Người nhận'),
                      TextField(
                        controller: _contactName,
                        textCapitalization: TextCapitalization.words,
                        style: AppTheme.manrope(size: 16),
                        decoration: const InputDecoration(hintText: 'Tên người nhận hàng'),
                      ),
                      const SizedBox(height: 16),
                      _label2('Số điện thoại người nhận'),
                      TextField(
                        controller: _contactNumber,
                        keyboardType: TextInputType.phone,
                        style: AppTheme.manrope(size: 16),
                        decoration: const InputDecoration(hintText: 'VD: 0912 345 678'),
                      ),
                      const SizedBox(height: 6),
                      Text('Để trống sẽ dùng tên và SĐT của tài khoản khi giao hàng.',
                          style: AppTheme.manrope(size: 12, color: AppColors.muted)),
                      const SizedBox(height: 16),
                      _label2('Nhãn (không bắt buộc)'),
                      TextField(
                        controller: _label,
                        style: AppTheme.manrope(size: 16),
                        decoration: const InputDecoration(hintText: 'VD: Nhà, Kho, Cửa hàng...'),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _isDefault,
                        onChanged: (v) => setState(() => _isDefault = v),
                        title: Text('Đặt làm địa chỉ mặc định', style: AppTheme.manrope(size: 15, weight: FontWeight.w600)),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Row(children: [
                          const Icon(Icons.error_outline, size: 18, color: AppColors.red),
                          const SizedBox(width: 6),
                          Expanded(child: Text(_error!, style: AppTheme.manrope(size: 13, color: AppColors.red))),
                        ]),
                      ],
                    ],
                  ),
          ),
          Container(
            decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFEEF1F5)))),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(_isEdit ? 'Lưu thay đổi' : 'Thêm địa chỉ'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _label2(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t, style: AppTheme.manrope(size: 14, weight: FontWeight.w700, color: AppColors.secondary)),
      );

  Widget _dropdown({
    required int? value,
    required List<Map<String, dynamic>> items,
    required String hint,
    required void Function(int?)? onChanged,
  }) {
    // đảm bảo value có trong items (tránh assert của DropdownButton)
    final ids = items.map((e) => (e['id'] as num).toInt()).toSet();
    final safeValue = value != null && ids.contains(value) ? value : null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.line)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          isExpanded: true,
          value: safeValue,
          hint: Text(hint, style: AppTheme.manrope(size: 15, color: AppColors.muted)),
          items: items
              .map((e) => DropdownMenuItem<int>(
                    value: (e['id'] as num).toInt(),
                    child: Text('${e['name'] ?? ''}', overflow: TextOverflow.ellipsis, style: AppTheme.manrope(size: 15)),
                  ))
              .toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }
}
