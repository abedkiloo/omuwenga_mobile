import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

class CbSurfaceCard extends StatelessWidget {
  const CbSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.onTap,
    this.elevated = true,
    this.actionWaiting = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final bool elevated;

  /// Amber left border + wash for manager waiting-approval rows.
  final bool actionWaiting;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      margin: margin,
      decoration: BoxDecoration(
        color: actionWaiting
            ? const Color(0x1AD97706)
            : AppColors.surface,
        borderRadius: BorderRadius.circular(AppColors.radius),
        border: Border.all(
          color: actionWaiting ? AppColors.warning : AppColors.border,
          width: actionWaiting ? 1.5 : 1,
        ),
        boxShadow: elevated ? AppColors.cardShadow : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppColors.radius),
        // IntrinsicHeight + LayoutBuilder (e.g. CbStatusPill) throws. Only
        // stretch the amber rail when actionWaiting needs equal-height sides.
        child: actionWaiting
            ? IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(width: 4, color: AppColors.warning),
                    Expanded(
                      child: Padding(padding: padding, child: child),
                    ),
                  ],
                ),
              )
            : Padding(padding: padding, child: child),
      ),
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppColors.radius),
        child: card,
      ),
    );
  }
}
