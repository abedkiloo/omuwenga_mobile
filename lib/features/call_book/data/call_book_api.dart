import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/network/api_client.dart';
import '../../../core/network/api_error_message.dart';
import '../../../core/result/result.dart';
import '../domain/call_book.dart';

/// HTTP access to the shared call book.
///
/// Reads one page of customers who still need a call, holds a customer while
/// the number is copied, and records the result. Error text comes from the
/// server and is not given a phone number by this client.
class CallBookApi {
  CallBookApi(this._client);

  final ApiClient _client;

  /// Load one day page, a place page, or a name, phone, or code search.
  ///
  /// [weekday] is 0–4. [page] is 1 or more. [pageSize] is clamped to 1–10.
  /// [search] is 0–100 characters. Blank keeps the uncalled list for that
  /// day. A search asks the server to look through the whole week, including
  /// customers already called. The request still sends `not_called`; the
  /// server ignores that filter while a search is present.
  ///
  /// [county], [subCounty], and [ward] are 0–100 characters each. Any one set
  /// turns on the place filter: the server then lists all matching customers
  /// (both called and not called) from every weekday and ignores [weekday].
  /// Blank values are not sent.
  ///
  /// Returns the page, or a failure whose message has no added phone number.
  Future<Result<CallBookPageData>> fetch({
    required int weekday,
    int page = 1,
    int pageSize = kCallBookPageSize,
    String search = '',
    String county = '',
    String subCounty = '',
    String ward = '',
  }) async {
    final safePage = page < 1 ? 1 : page;
    final safeSize = pageSize.clamp(1, kCallBookPageSize);
    final safeDay = weekday.clamp(0, 4);
    final term = _clipText(search);
    final place = _clipText(county);
    final sub = _clipText(subCounty);
    final wardText = _clipText(ward);
    final query = [
      'scope=week',
      'status=not_called',
      'page=$safePage',
      'page_size=$safeSize',
      'weekday=$safeDay',
      if (term.isNotEmpty) 'search=${Uri.encodeQueryComponent(term)}',
      if (place.isNotEmpty) 'county=${Uri.encodeQueryComponent(place)}',
      if (sub.isNotEmpty) 'sub_county=${Uri.encodeQueryComponent(sub)}',
      if (wardText.isNotEmpty) 'ward=${Uri.encodeQueryComponent(wardText)}',
    ].join('&');
    final response = await _client.get('sales/call-book/?$query');
    return _decode(response, CallBookPageData.fromJson);
  }

  /// Record the cell-phone call.
  ///
  /// [customerId] is a positive customer id. [outcome] is `called`,
  /// `ask_later`, `no_answer`, or `unreachable`. [summary] is 0–500
  /// characters. [followUpOn] is blank or `YYYY-MM-DD`. [followUpTime] is
  /// blank or `HH:MM`, and is required by the server for call later.
  ///
  /// Returns success, or the server message. Does not add a phone number.
  Future<Result<bool>> mark({
    required int customerId,
    required String outcome,
    String summary = '',
    String followUpOn = '',
    String followUpTime = '',
  }) async {
    final response = await _client.post(
      'sales/call-book/$customerId/mark/',
      body: {
        'outcome': outcome,
        'request_summary': summary.length > 500 ? summary.substring(0, 500) : summary,
        'follow_up_on': followUpOn,
        'follow_up_time': followUpTime,
      },
    );
    return _ok(response);
  }

  /// Reserve the customer while the number is copied.
  ///
  /// [customerId] is a positive customer id. Same-day claims last until the
  /// end of the Nairobi calendar day. Older short holds last 1–30 minutes.
  ///
  /// Returns success, or the server message.
  Future<Result<bool>> hold(int customerId) async {
    final response = await _client.post('sales/call-book/$customerId/hold/');
    return _ok(response);
  }

  /// Who called on one Nairobi calendar day.
  ///
  /// [date] is `YYYY-MM-DD`, or blank for today. [page] is 1 or more.
  /// [pageSize] is clamped to 1–100. Phone numbers are never returned.
  ///
  /// Returns the day log, or a failure whose message has no phone number.
  Future<Result<CallDayLog>> dayLog({
    String date = '',
    int page = 1,
    int pageSize = 50,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final safeSize = pageSize.clamp(1, 100);
    final day = date.trim();
    final query = [
      'page=$safePage',
      'page_size=$safeSize',
      if (day.isNotEmpty) 'date=${Uri.encodeQueryComponent(day)}',
    ].join('&');
    final response = await _client.get('sales/call-book/day-log/?$query');
    return _decode(response, CallDayLog.fromJson);
  }

  /// Parse a JSON object body.
  ///
  /// [response] is the HTTP result. [parse] builds the value from the map.
  /// A non-2xx body is turned into its error text and is not given a phone.
  ///
  /// Returns the parsed value, or a failure.
  Result<T> _decode<T>(
    Result<http.Response> response,
    T Function(Map<String, dynamic>) parse,
  ) {
    if (response.isFailure) {
      final failure = response as Failure<http.Response>;
      return Failure(failure.error, failure.stackTrace);
    }
    final res = response.getOrThrow();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return Failure(apiErrorMessage(res.body, fallback: 'Could not open the call centre.'));
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map) {
      return Failure('Could not open the call centre.');
    }
    return Success(parse(Map<String, dynamic>.from(decoded)));
  }

  /// Trim a filter value and cut it to 100 characters.
  ///
  /// [value] may be any text. Returns '' for blank input.
  String _clipText(String value) {
    final trimmed = value.trim();
    return trimmed.length > 100 ? trimmed.substring(0, 100) : trimmed;
  }

  /// Accept a 2xx body and ignore its payload.
  ///
  /// [response] is the HTTP result. A failure keeps the server message.
  ///
  /// Returns true, or a failure.
  Result<bool> _ok(Result<http.Response> response) {
    if (response.isFailure) {
      final failure = response as Failure<http.Response>;
      return Failure(failure.error, failure.stackTrace);
    }
    final res = response.getOrThrow();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return Failure(
        apiErrorMessage(res.body, fallback: 'Could not save this call.'),
      );
    }
    return const Success(true);
  }
}
