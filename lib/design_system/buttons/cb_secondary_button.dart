import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Full-width brand-gold CTA — distinct from [CbPrimaryButton] navy.
///
/// Use for secondary conspicuous actions (Hold, Add another, Continue later).
class CbSecondaryButton extends StatelessWidget {
  const CbSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  /// Button label (keep short; ~1–40 chars).
  final String label;

  /// Tap handler; null disables the button.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.secondary,
          foregroundColor: AppColors.secondaryForeground,
        ),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}
