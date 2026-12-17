import 'dart:convert';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_error_message.dart';
import '../../../core/result/result.dart';
import '../domain/leave.dart';

/// Thrown when the leave HTTP API returns a non-success body.
class LeaveApiException implements Exception {
  LeaveApiException(this.message);

  /// User-facing message, typically under 300 characters.
  final String message;

  @override
  String toString() => message;
}

/// HTTP client for employees leave requests, allowance, and coverage.
class LeaveApi {
  LeaveApi(this._client);

  final ApiClient _client;

  /// List leave the signed-in person may see.
  ///
  /// Optional [userId] (1+) filters one person. Optional [status] is
  /// `pending` / `approved` / `rejected`. Returns up to 100 rows plus
  /// the caller's allowance.
  Future<Result<LeaveListPayload>> list({
    int? userId,
    String? status,
  }) async {
    final q = <String, String>{};
    if (userId != null && userId > 0) q['user_id'] = '$userId';
    final st = (status ?? '').trim();
    if (st.isNotEmpty) q['status'] = st;
    final qs = q.entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    final path =
        qs.isEmpty ? 'employees/leave-requests/' : 'employees/leave-requests/?$qs';
    final res = await _client.get(path);
    if (res.isFailure) return Failure((res as Failure).error);
    final response = res.getOrThrow();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return Failure(
        LeaveApiException(
          apiErrorMessage(response.body, fallback: 'Leave could not be loaded.'),
        ),
      );
    }
    try {
      final data = jsonDecode(response.body);
      if (data is! Map) {
        return Failure(LeaveApiException('Invalid leave payload'));
      }
      return Success(
        LeaveListPayload.fromJson(Map<String, dynamic>.from(data)),
      );
    } on Object catch (e, st) {
      return Failure(e, st);
    }
  }

  /// File one day off or sick day.
  ///
  /// [kind] is `leave` or `sick`. [day] is `YYYY-MM-DD`. [note] is 0–300
  /// characters. Returns the pending row.
  Future<Result<LeaveRequest>> create({
    required String kind,
    required String day,
    String note = '',
  }) {
    return _sendMap(
      'employees/leave-requests/',
      {
        'kind': kind.trim(),
        'day': day.trim(),
        'note': note.trim(),
      },
      LeaveRequest.fromJson,
      'The request was not saved.',
    );
  }

  /// Approve or decline one pending request.
  ///
  /// [id] is 1+. [decision] is `approved` or `rejected`. [note] is required
  /// when declining (1–300 characters after trim).
  Future<Result<LeaveRequest>> decide(
    int id,
    String decision, {
    String note = '',
  }) {
    return _sendMap(
      'employees/leave-requests/$id/decide/',
      {
        'decision': decision.trim(),
        'note': note.trim(),
      },
      LeaveRequest.fromJson,
      'That decision was not saved.',
    );
  }

  /// Shop allowance + people for settings (approvers only).
  Future<Result<LeaveAllowanceConfig>> allowanceConfig() async {
    final res = await _client.get('employees/leave-allowance/');
    if (res.isFailure) return Failure((res as Failure).error);
    final response = res.getOrThrow();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return Failure(
        LeaveApiException(
          apiErrorMessage(
            response.body,
            fallback: 'Leave settings could not be loaded.',
          ),
        ),
      );
    }
    try {
      final data = jsonDecode(response.body);
      if (data is! Map) {
        return Failure(LeaveApiException('Invalid allowance payload'));
      }
      return Success(
        LeaveAllowanceConfig.fromJson(Map<String, dynamic>.from(data)),
      );
    } on Object catch (e, st) {
      return Failure(e, st);
    }
  }

  /// Save shop default days (0–31) or one person's override.
  ///
  /// When [userId] is set, [monthlyLeaveDays] may be null to clear the
  /// override. Returns shop days map or the person row as a dynamic map
  /// payload wrapped for the caller via [LeaveAllowanceConfig] refresh.
  Future<Result<Map<String, dynamic>>> saveAllowance({
    required int? monthlyLeaveDays,
    int? userId,
  }) async {
    final body = <String, dynamic>{
      'monthly_leave_days': monthlyLeaveDays,
    };
    if (userId != null) body['user_id'] = userId;
    final res = await _client.patch(
      'employees/leave-allowance/',
      body: body,
    );
    if (res.isFailure) return Failure((res as Failure).error);
    final response = res.getOrThrow();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return Failure(
        LeaveApiException(
          apiErrorMessage(
            response.body,
            fallback: 'That number was not saved.',
          ),
        ),
      );
    }
    try {
      final data = jsonDecode(response.body);
      if (data is! Map) {
        return Failure(LeaveApiException('Invalid save response'));
      }
      return Success(Map<String, dynamic>.from(data));
    } on Object catch (e, st) {
      return Failure(e, st);
    }
  }

  /// Monday–Sunday coverage for people the viewer may supervise.
  ///
  /// [weekStart] is any `YYYY-MM-DD` in the week (normalized server-side).
  Future<Result<LeaveCoverageWeek>> coverage({String? weekStart}) async {
    final day = (weekStart ?? '').trim();
    final path = day.isEmpty
        ? 'employees/leave-coverage/'
        : 'employees/leave-coverage/?week_start=${Uri.encodeQueryComponent(day)}';
    final res = await _client.get(path);
    if (res.isFailure) return Failure((res as Failure).error);
    final response = res.getOrThrow();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return Failure(
        LeaveApiException(
          apiErrorMessage(
            response.body,
            fallback: 'Coverage could not be loaded.',
          ),
        ),
      );
    }
    try {
      final data = jsonDecode(response.body);
      if (data is! Map) {
        return Failure(LeaveApiException('Invalid coverage payload'));
      }
      return Success(
        LeaveCoverageWeek.fromJson(Map<String, dynamic>.from(data)),
      );
    } on Object catch (e, st) {
      return Failure(e, st);
    }
  }

  Future<Result<T>> _sendMap<T>(
    String path,
    Map<String, dynamic> body,
    T Function(Map<String, dynamic>) parse,
    String fallback,
  ) async {
    final res = await _client.post(path, body: body);
    if (res.isFailure) return Failure((res as Failure).error);
    final response = res.getOrThrow();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return Failure(
        LeaveApiException(apiErrorMessage(response.body, fallback: fallback)),
      );
    }
    try {
      final data = jsonDecode(response.body);
      if (data is! Map) {
        return Failure(LeaveApiException(fallback));
      }
      return Success(parse(Map<String, dynamic>.from(data)));
    } on Object catch (e, st) {
      return Failure(e, st);
    }
  }
}
