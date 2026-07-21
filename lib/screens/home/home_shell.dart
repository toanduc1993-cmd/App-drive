import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/cart_provider.dart';
import '../../providers/providers.dart';
import '../../providers/region_provider.dart';
import '../../theme/app_theme.dart';
import '../account/account_screen.dart';
import '../cart/cart_screen.dart';
import '../catalog/catalog_screen.dart';
import '../orders/orders_screen.dart';
import 'home_screen.dart';

/// Khung chính: bottom nav 5 tab (Trang chủ / Danh mục / Giỏ hàng / Đơn hàng / Tài khoản).
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  final Set<int> _visited = {0};

  void _go(int i) {
    setState(() => _visited.add(i));
    ref.read(homeTabProvider.notifier).state = i;
  }

  @override
  Widget build(BuildContext context) {
    // Tab giữ ở provider để màn push bên trên (chi tiết đơn → đặt lại) chuyển tab được.
    final index = ref.watch(homeTabProvider);
    _visited.add(index);
    final region = ref.watch(regionProvider).current;
    ref.watch(cartProvider); // cập nhật badge khi giỏ đổi
    final cartCount = region == null ? 0 : ref.read(cartProvider.notifier).countFor(region.id);

    final tabs = [
      HomeScreen(onNavigate: _go),
      const CatalogScreen(),
      const CartScreen(),
      const OrdersScreen(),
      const AccountScreen(),
    ];

    return Scaffold(
      body: IndexedStack(
        index: index,
        children: List.generate(tabs.length, (i) => _visited.contains(i) ? tabs[i] : const SizedBox.shrink()),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: _go,
        destinations: [
          const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Trang chủ'),
          const NavigationDestination(icon: Icon(Icons.grid_view_outlined), selectedIcon: Icon(Icons.grid_view_rounded), label: 'Danh mục'),
          NavigationDestination(
            icon: _cartIcon(cartCount, false),
            selectedIcon: _cartIcon(cartCount, true),
            label: 'Giỏ hàng',
          ),
          const NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long_rounded), label: 'Đơn hàng'),
          const NavigationDestination(icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: 'Tài khoản'),
        ],
      ),
    );
  }

  Widget _cartIcon(int count, bool selected) {
    final icon = Icon(selected ? Icons.shopping_cart_rounded : Icons.shopping_cart_outlined);
    if (count <= 0) return icon;
    return Badge(
      backgroundColor: AppColors.amber,
      textColor: AppColors.ink,
      label: Text('$count', style: AppTheme.manrope(size: 11, weight: FontWeight.w800, color: AppColors.ink)),
      child: icon,
    );
  }
}
