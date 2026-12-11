import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../data/call_book_api.dart';
import '../domain/call_book.dart';

final callBookApiProvider = Provider<CallBookApi>((ref) {
  return CallBookApi(ref.watch(apiClientProvider));
});

/// Screen state for one day page of the call centre.
class CallBookView {
  const CallBookView({
    this.book,
    this.weekday = 0,
    this.page = 1,
    this.search = '',
    this.county = '',
    this.subCounty = '',
    this.ward = '',
    this.loading = false,
    this.error = '',
    this.booted = false,
    this.tab = 'list',
    this.dayLog,
    this.dayLogDate = '',
    this.dayLogLoading = false,
    this.dayLogError = '',
  });

  final CallBookPageData? book;
  final int weekday;
  final int page;
  final String search;

  /// Chosen county for the place filter, 0–100 characters. Blank means none.
  final String county;

  /// Chosen sub-county inside [county], 0–100 characters. Blank means none.
  final String subCounty;

  /// Chosen ward inside [subCounty], 0–100 characters. Blank means none.
  final String ward;
  final bool loading;
  final String error;
  final bool booted;

  /// `list` for the working queue, or `day-log` for who called.
  final String tab;
  final CallDayLog? dayLog;

  /// `YYYY-MM-DD` for the who-called view. Blank means today on the server.
  final String dayLogDate;
  final bool dayLogLoading;
  final String dayLogError;

  /// True when a county, sub-county, or ward is chosen. The list then spans every day.
  bool get placeMode => county.isNotEmpty || subCounty.isNotEmpty || ward.isNotEmpty;

  /// Counties and sub-counties offered by the server. Empty when the feature is off.
  List<CallBookLocation> get locations => book?.locations ?? const [];

  /// Customers on this page. Search and place mode keep called customers in the list.
  List<CallBookRow> get rows {
    final results = book?.results ?? const <CallBookRow>[];
    if (search.trim().isNotEmpty || placeMode) return results;
    return visibleCallRows(results);
  }

  int get total => book?.count ?? rows.length;

  int get pageCount {
    final pages = (total / kCallBookPageSize).ceil();
    return pages < 1 ? 1 : pages;
  }

  CallBookView copyWith({
    CallBookPageData? book,
    int? weekday,
    int? page,
    String? search,
    String? county,
    String? subCounty,
    String? ward,
    bool? loading,
    String? error,
    bool? booted,
    String? tab,
    CallDayLog? dayLog,
    String? dayLogDate,
    bool? dayLogLoading,
    String? dayLogError,
    bool clearDayLog = false,
  }) {
    return CallBookView(
      book: book ?? this.book,
      weekday: weekday ?? this.weekday,
      page: page ?? this.page,
      search: search ?? this.search,
      county: county ?? this.county,
      subCounty: subCounty ?? this.subCounty,
      ward: ward ?? this.ward,
      loading: loading ?? this.loading,
      error: error ?? this.error,
      booted: booted ?? this.booted,
      tab: tab ?? this.tab,
      dayLog: clearDayLog ? null : (dayLog ?? this.dayLog),
      dayLogDate: dayLogDate ?? this.dayLogDate,
      dayLogLoading: dayLogLoading ?? this.dayLogLoading,
      dayLogError: dayLogError ?? this.dayLogError,
    );
  }
}

/// Loads the paged day list and moves between days and pages.
class CallBookController extends Notifier<CallBookView> {
  @override
  CallBookView build() => const CallBookView();

  /// Reload the current day and page.
  ///
  /// The first successful load follows today's weekday from the summary.
  /// An empty page after page 1 steps back one page and loads that page.
  ///
  /// Returns when the request finishes. No local writes.
  Future<void> load() async {
    final requestedPage = state.page;
    final requestedDay = state.weekday;
    state = state.copyWith(loading: true, error: '');
    final result = await ref.read(callBookApiProvider).fetch(
          weekday: requestedDay,
          page: requestedPage,
          search: state.search,
          county: state.county,
          subCounty: state.subCounty,
          ward: state.ward,
        );
    await result.when(
      success: (book) async {
        var day = requestedDay;
        var booted = state.booted;
        if (!booted) {
          booted = true;
          day = book.summary.isCallDay ? book.summary.weekday.clamp(0, 4) : 0;
        }
        if (book.results.isEmpty && requestedPage > 1) {
          state = state.copyWith(
            book: book,
            loading: false,
            booted: booted,
            weekday: day,
            page: requestedPage - 1,
          );
          await load();
          return;
        }
        state = state.copyWith(
          book: book,
          loading: false,
          error: '',
          booted: booted,
          weekday: day,
          page: requestedPage,
        );
        if (booted && day != requestedDay) {
          state = state.copyWith(weekday: day, page: 1);
          await load();
        }
      },
      failure: (error, _) async {
        state = state.copyWith(loading: false, error: '$error');
      },
    );
  }

  /// Show another weekday from page 1.
  ///
  /// [weekday] is clamped to 0–4.
  ///
  /// Returns when that page has loaded.
  Future<void> setWeekday(int weekday) async {
    state = state.copyWith(weekday: weekday.clamp(0, 4), page: 1, booted: true);
    await load();
  }

  /// Find a customer by name, phone, or code.
  ///
  /// [value] is trimmed to 100 characters. Blank returns to the day list.
  /// The page goes back to 1.
  ///
  /// Returns when that search has loaded.
  Future<void> setSearch(String value) async {
    final trimmed = value.trim();
    final next = trimmed.length > 100 ? trimmed.substring(0, 100) : trimmed;
    if (next == state.search) return;
    state = state.copyWith(search: next, page: 1, booted: true);
    await load();
  }

  /// Choose a county for the place filter, or '' for all counties.
  ///
  /// [value] is trimmed to 100 characters. Changing the county clears the
  /// sub-county and ward, and goes back to page 1. Choosing the same county
  /// does nothing.
  ///
  /// Returns when that place has loaded.
  Future<void> setCounty(String value) async {
    final trimmed = value.trim();
    final next = trimmed.length > 100 ? trimmed.substring(0, 100) : trimmed;
    if (next == state.county) return;
    state = state.copyWith(county: next, subCounty: '', ward: '', page: 1, booted: true);
    await load();
  }

  /// Choose a sub-county inside the chosen county, or '' for all of them.
  ///
  /// [value] is trimmed to 100 characters. Clears the ward and goes back to
  /// page 1. Choosing the same sub-county does nothing.
  ///
  /// Returns when that place has loaded.
  Future<void> setSubCounty(String value) async {
    final trimmed = value.trim();
    final next = trimmed.length > 100 ? trimmed.substring(0, 100) : trimmed;
    if (next == state.subCounty) return;
    state = state.copyWith(subCounty: next, ward: '', page: 1, booted: true);
    await load();
  }

  /// Choose a ward inside the chosen sub-county, or '' for all of them.
  ///
  /// [value] is trimmed to 100 characters. Goes back to page 1. Choosing the
  /// same ward does nothing.
  ///
  /// Returns when that place has loaded.
  Future<void> setWard(String value) async {
    final trimmed = value.trim();
    final next = trimmed.length > 100 ? trimmed.substring(0, 100) : trimmed;
    if (next == state.ward) return;
    state = state.copyWith(ward: next, page: 1, booted: true);
    await load();
  }

  /// Show another page of the same day.
  ///
  /// [page] below 1 becomes 1.
  ///
  /// Returns when that page has loaded.
  Future<void> setPage(int page) async {
    state = state.copyWith(page: page < 1 ? 1 : page, booted: true);
    await load();
  }

  /// Switch between the working list and who called.
  ///
  /// [tab] is `list` or `day-log`. Opening who-called loads that day.
  ///
  /// Returns when the selected view is ready.
  Future<void> setTab(String tab) async {
    final next = tab == 'day-log' ? 'day-log' : 'list';
    state = state.copyWith(tab: next, dayLogError: '');
    if (next == 'day-log') {
      await loadDayLog();
    }
  }

  /// Change the who-called calendar day.
  ///
  /// [date] is `YYYY-MM-DD` or blank for today. Reloads the day log.
  ///
  /// Returns when the log has loaded.
  Future<void> setDayLogDate(String date) async {
    final trimmed = date.trim();
    final next = trimmed.length > 10 ? trimmed.substring(0, 10) : trimmed;
    state = state.copyWith(dayLogDate: next);
    await loadDayLog();
  }

  /// Reload who called on [CallBookView.dayLogDate].
  ///
  /// Blank date asks the server for today. Does not change the working list.
  ///
  /// Returns when the request finishes.
  Future<void> loadDayLog() async {
    state = state.copyWith(dayLogLoading: true, dayLogError: '');
    final result = await ref.read(callBookApiProvider).dayLog(
          date: state.dayLogDate,
        );
    result.when(
      success: (log) {
        state = state.copyWith(
          dayLog: log,
          dayLogLoading: false,
          dayLogError: '',
          dayLogDate: state.dayLogDate.isEmpty ? log.day : state.dayLogDate,
        );
      },
      failure: (error, _) {
        state = state.copyWith(
          dayLogLoading: false,
          dayLogError: '$error',
          clearDayLog: true,
        );
      },
    );
  }
}

final callBookControllerProvider =
    NotifierProvider<CallBookController, CallBookView>(CallBookController.new);
