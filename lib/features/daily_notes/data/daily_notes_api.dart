import 'dart:convert';

import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/daily_note.dart';

class DailyNotesApiException implements Exception {
  DailyNotesApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class DailyNotesApi {
  DailyNotesApi(this._client);
  final ApiClient _client;

  Future<Result<List<DailyNote>>> listNotes({String? noteDate}) {
    final query = noteDate == null || noteDate.isEmpty
        ? ''
        : '?note_date=${Uri.encodeQueryComponent(noteDate)}&page_size=50';
    return _getList('daily-notes/notes/$query', DailyNote.fromJson);
  }

  Future<Result<List<DailyTaskItem>>> listTasks({String? taskDate}) {
    final query = taskDate == null || taskDate.isEmpty
        ? ''
        : '?task_date=${Uri.encodeQueryComponent(taskDate)}&page_size=50';
    return _getList('daily-notes/tasks/$query', DailyTaskItem.fromJson);
  }

  Future<Result<List<DailyNote>>> blocking() {
    return _getList('daily-notes/notes/blocking/', DailyNote.fromJson);
  }

  Future<Result<List<DailyStaffOption>>> staff() {
    return _getList('daily-notes/notes/staff/', DailyStaffOption.fromJson);
  }

  Future<Result<List<DailyRoleOption>>> roles() {
    return _getList('daily-notes/notes/roles/', DailyRoleOption.fromJson);
  }

  /// People who can be asked to look at a finished note, excluding the caller.
  ///
  /// [query] is 0–80 characters of a name. Blank returns the first page.
  ///
  /// Returns id and display name only. A failure message is not given a phone.
  Future<Result<List<DailyStaffOption>>> reviewers({String query = ''}) {
    final term = query.trim();
    final safe = term.length > 80 ? term.substring(0, 80) : term;
    final path = safe.isEmpty
        ? 'daily-notes/notes/reviewers/'
        : 'daily-notes/notes/reviewers/?q=${Uri.encodeQueryComponent(safe)}';
    return _getList(path, DailyStaffOption.fromJson);
  }

  /// Ask 1–5 colleagues to review a finished note.
  ///
  /// [id] is the note. [userIds] holds 1–5 staff ids, each 1 or greater.
  ///
  /// Returns the updated note, or the server message.
  Future<Result<DailyNote>> requestReview(int id, List<int> userIds) {
    final ids = [
      for (final userId in userIds)
        if (userId > 0) userId,
    ].take(5).toList();
    return _sendMap(
      'daily-notes/notes/$id/request-review/',
      {'user_ids': ids},
      DailyNote.fromJson,
      'Could not ask for a review',
    );
  }

  /// The person who was asked marks the note reviewed.
  ///
  /// [noteId] and [reviewId] are positive ids. [comment] is 0–500 characters.
  ///
  /// Returns the updated note, or the server message.
  Future<Result<DailyNote>> completeReview(
    int noteId,
    int reviewId,
    String comment,
  ) {
    final text = comment.trim();
    return _sendMap(
      'daily-notes/notes/$noteId/reviews/$reviewId/complete/',
      {'comment': text.length > 500 ? text.substring(0, 500) : text},
      DailyNote.fromJson,
      'Could not mark this reviewed',
    );
  }

  Future<Result<DailyNote>> createNote(
    Map<String, dynamic> body, {
    List<int>? imageBytes,
    String imageFileName = 'note.jpg',
    String imageContentType = 'image/jpeg',
  }) {
    if (imageBytes == null || imageBytes.isEmpty) {
      return _sendMap(
        'daily-notes/notes/',
        body,
        DailyNote.fromJson,
        'Save note failed',
      );
    }
    return _sendMultipart(
      'daily-notes/notes/',
      fields: {
        for (final e in body.entries)
          if (e.value != null) e.key: e.value.toString(),
      },
      fileBytes: imageBytes,
      fileName: imageFileName,
      contentType: imageContentType,
      parse: DailyNote.fromJson,
      label: 'Save note failed',
    );
  }

  Future<Result<DailyNote>> updateNote(
    int id,
    Map<String, dynamic> body, {
    List<int>? imageBytes,
    String imageFileName = 'note.jpg',
    String imageContentType = 'image/jpeg',
  }) {
    if (imageBytes == null || imageBytes.isEmpty) {
      return _sendMap(
        'daily-notes/notes/$id/',
        body,
        DailyNote.fromJson,
        'Update note failed',
        put: true,
      );
    }
    return _sendMultipart(
      'daily-notes/notes/$id/',
      fields: {
        for (final e in body.entries)
          if (e.value != null) e.key: e.value.toString(),
      },
      fileBytes: imageBytes,
      fileName: imageFileName,
      contentType: imageContentType,
      parse: DailyNote.fromJson,
      label: 'Update note failed',
      put: true,
    );
  }

  Future<Result<DailyNote>> moveNote(int id, String column) {
    return _sendMap(
      'daily-notes/notes/$id/',
      {'board_column': column},
      DailyNote.fromJson,
      'Move note failed',
      patch: true,
    );
  }

  Future<Result<DailyNote>> toggleNote(int id) {
    return _sendMap(
      'daily-notes/notes/$id/toggle-done/',
      const {},
      DailyNote.fromJson,
      'Tick note failed',
    );
  }

  Future<Result<DailyTaskItem>> toggleTask(int id) {
    return _sendMap(
      'daily-notes/tasks/$id/toggle-done/',
      const {},
      DailyTaskItem.fromJson,
      'Tick task failed',
    );
  }

  Future<Result<List<T>>> _getList<T>(
    String path,
    T Function(Map<String, dynamic>) parse,
  ) async {
    final res = await _client.get(path);
    if (res.isFailure) return Failure((res as Failure).error);
    final response = res.getOrThrow();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return Failure(
        DailyNotesApiException(
          _errorMessage(response.body, 'Load failed (${response.statusCode})'),
        ),
      );
    }
    try {
      final data = jsonDecode(response.body);
      final rows = data is Map ? data['results'] : data;
      if (rows is! List) {
        return Failure(DailyNotesApiException('Invalid notes payload'));
      }
      return Success([
        for (final row in rows)
          if (row is Map) parse(Map<String, dynamic>.from(row)),
      ]);
    } on Object catch (e, st) {
      return Failure(e, st);
    }
  }

  Future<Result<T>> _sendMap<T>(
    String path,
    Map<String, dynamic> body,
    T Function(Map<String, dynamic>) parse,
    String label, {
    bool put = false,
    bool patch = false,
  }) async {
    final res = patch
        ? await _client.patch(path, body: body)
        : put
            ? await _client.put(path, body: body)
            : await _client.post(path, body: body);
    if (res.isFailure) return Failure((res as Failure).error);
    final response = res.getOrThrow();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return Failure(DailyNotesApiException(_errorMessage(response.body, label)));
    }
    try {
      final data = jsonDecode(response.body);
      if (data is! Map) {
        return Failure(DailyNotesApiException('Invalid payload'));
      }
      return Success(parse(Map<String, dynamic>.from(data)));
    } on Object catch (e, st) {
      return Failure(e, st);
    }
  }

  Future<Result<T>> _sendMultipart<T>(
    String path, {
    required Map<String, String> fields,
    required List<int> fileBytes,
    required String fileName,
    required String contentType,
    required T Function(Map<String, dynamic>) parse,
    required String label,
    bool put = false,
  }) async {
    final res = put
        ? await _client.putMultipart(
            path,
            fields: fields,
            fileField: 'image',
            fileBytes: fileBytes,
            fileName: fileName,
            contentType: contentType,
          )
        : await _client.postMultipart(
            path,
            fields: fields,
            fileField: 'image',
            fileBytes: fileBytes,
            fileName: fileName,
            contentType: contentType,
          );
    if (res.isFailure) return Failure((res as Failure).error);
    final response = res.getOrThrow();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return Failure(DailyNotesApiException(_errorMessage(response.body, label)));
    }
    try {
      final data = jsonDecode(response.body);
      if (data is! Map) {
        return Failure(DailyNotesApiException('Invalid payload'));
      }
      return Success(parse(Map<String, dynamic>.from(data)));
    } on Object catch (e, st) {
      return Failure(e, st);
    }
  }

  String _errorMessage(String body, String fallback) {
    try {
      final data = jsonDecode(body);
      if (data is Map) {
        if (data['error'] != null) return data['error'].toString();
        if (data['detail'] != null) return data['detail'].toString();
        final first = data.values.expand((v) => v is List ? v : [v]).firstWhere(
          (v) => v != null,
          orElse: () => fallback,
        );
        return first.toString();
      }
    } on Object {
      /* ignore */
    }
    return fallback;
  }
}
