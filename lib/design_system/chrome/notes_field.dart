import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Shared outline decoration for tall typing boxes (claims, expenses, notes).
InputDecoration tallTypingDecoration({
  required String label,
  String? hint,
  String? helperText,
}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    helperText: helperText,
    alignLabelWithHint: true,
    filled: true,
    fillColor: AppColors.soft,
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
  );
}

/// A tall notes box that stays easy to see and type in.
///
/// [key] is the field key tests tap. [controller] holds the text, 0–500
/// characters when [maxLength] is set. [label] is the field name, at most
/// 80 characters. [hint] is optional helper text, at most 120 characters.
/// [minLines] / [maxLines] default to 5–8 so long claims fit. [onChanged]
/// runs after each edit. Returns the field. Does not save.
Widget notesField({
  Key? key,
  required TextEditingController controller,
  required String label,
  String? hint,
  String? helperText,
  int? maxLength,
  int minLines = 5,
  int maxLines = 8,
  TextInputAction textInputAction = TextInputAction.newline,
  ValueChanged<String>? onChanged,
}) {
  final lines = minLines < 1 ? 1 : minLines;
  final cappedMax = maxLines < lines ? lines : maxLines;
  return TextField(
    key: key,
    controller: controller,
    minLines: lines,
    maxLines: cappedMax,
    maxLength: maxLength,
    textInputAction: textInputAction,
    textCapitalization: TextCapitalization.sentences,
    keyboardType: TextInputType.multiline,
    style: const TextStyle(fontSize: 16, height: 1.45, color: AppColors.foreground),
    decoration: tallTypingDecoration(
      label: label,
      hint: hint,
      helperText: helperText,
    ),
    onChanged: onChanged,
  );
}
