import 'dart:ui';

import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

class NavItem {
  const NavItem(this.icon, this.label);
  final IconData icon;
  final String label;
}

/// Barra flutuante grafite com o botão de ação principal saltado no centro.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
    required this.centerIcon,
    required this.onCenter,
  }) : assert(items.length == 4);

  final List<NavItem> items;
  final int index;
  final ValueChanged<int> onTap;
  final IconData centerIcon;
  final VoidCallback onCenter;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 14 + bottom),
      child: SizedBox(
        height: 82,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomCenter,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Container(
                  height: 68,
                  decoration: BoxDecoration(
                    color: AppColors.graphite.withValues(alpha: 0.86),
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(color: AppColors.white.withValues(alpha: 0.12)),
                  ),
                  child: Row(
                    children: [
                      _item(0),
                      _item(1),
                      const SizedBox(width: 80),
                      _item(2),
                      _item(3),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: -14,
              child: GestureDetector(
                onTap: onCenter,
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppColors.white, width: 4),
                    boxShadow: [
                      BoxShadow(color: AppColors.accent.withValues(alpha: 0.45), blurRadius: 20, offset: const Offset(0, 8)),
                    ],
                  ),
                  child: Icon(centerIcon, color: AppColors.white, size: 32),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(int i) {
    final ativo = i == index;
    final cor = ativo ? AppColors.white : AppColors.white.withValues(alpha: 0.5);
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => onTap(i),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(items[i].icon, color: cor, size: 24),
            const SizedBox(height: 3),
            Text(items[i].label, style: TextStyle(color: cor, fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              width: ativo ? 18 : 0,
              height: 3,
              decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(2)),
            ),
          ],
        ),
      ),
    );
  }
}
