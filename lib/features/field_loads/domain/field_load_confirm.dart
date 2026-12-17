/// Confirmation copy for major field-load actions on mobile.
library;

/// Save / submit a written load with [itemCount] product lines (0–100).
String confirmSaveFieldLoadMessage(int itemCount) {
  final n = itemCount < 0 ? 0 : itemCount;
  final items = n == 1 ? '1 item' : '$n items';
  return 'Are you sure you want to save the field load with $items?';
}

/// Manager approving issue quantities for [itemCount] lines.
String confirmApproveIssueMessage(int itemCount) {
  final n = itemCount < 0 ? 0 : itemCount;
  final items = n == 1 ? '1 item' : '$n items';
  return 'Are you sure you want to approve these units for $items? Shop stock will leave for this load.';
}

/// Agent submitting a return count. [hasMismatch] when any line ≠ taken − sold.
String confirmSubmitReturnMessage({
  required int itemCount,
  required bool hasMismatch,
}) {
  if (hasMismatch) {
    return 'Are you sure you want to send this field load return? Some counts are not matching with units returned.';
  }
  final n = itemCount < 0 ? 0 : itemCount;
  final items = n == 1 ? '1 item' : '$n items';
  return 'Are you sure you want to send the return count for $items?';
}

/// Manager accepting a return. [hasMismatchOrShortage] triggers the outlier warning.
String confirmAcceptReturnMessage({
  required int itemCount,
  required bool hasMismatchOrShortage,
}) {
  if (hasMismatchOrShortage) {
    return 'Are you sure you want to approve this field load which are not matching with unit returned? Missing units will be recorded against the load.';
  }
  final n = itemCount < 0 ? 0 : itemCount;
  final items = n == 1 ? '1 item' : '$n items';
  return 'Are you sure you want to approve these units and close the field load ($items)?';
}
