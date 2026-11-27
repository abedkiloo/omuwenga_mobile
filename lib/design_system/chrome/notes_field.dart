import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// A tall notes box that stays easy to see and type in.
///
/// [key] is the field key tests tap. [controller] holds the text, 0–500
/// characters when [maxLength] is set. [label] is the field name, at most
/// 80 characters. [hint] is optional helper text, at most 120 characters.
/// [onChanged] runs after each edit. Returns the field. Does not save.
Widget notesField({
  Key? key,
  required TextEditingController controller,
  required String label,
  String? hint,
  int? maxLength,
  ValueChanged<String>? onChanged,
}) {
  return TextField(
    key: key,
    controller: controller,
    minLines: 5,
    maxLines: 8,
    maxLength: maxLength,
    textCapitalization: TextCapitalization.sentences,
    style: const TextStyle(fontSize: 16, height: 1.45, color: AppColors.foreground),
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      alignLabelWithHint: true,
      filled: true,
      fillColor: AppColors.secondary,
      contentPadding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
      border: const OutlineInputBorder(
        borderSide: BorderSide(color: AppColors.border, width: 1.5),
      ),
      enabledBorder: const OutlineInputBorder(
        borderSide: BorderSide(color: AppColors.border, width: 1.5),
      ),
      focusedBorder: const OutlineInputBorder(
        borderSide: BorderSide(color: AppColors.primary, width: 2),
      ),
    ),
    onChanged: onChanged,
  );
}
