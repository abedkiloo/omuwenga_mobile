import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/pickers/date_time_pickers.dart';
import '../../../design_system/chrome/notes_field.dart';
import '../../../core/result/result.dart';
import '../../../core/theme/app_colors.dart';
import '../application/call_book_controller.dart';
import '../domain/call_book.dart';

/// Call centre on the phone.
///
/// Staff copy a number and call on their own phone, then record the result.
/// The list is ten customers at a time. A recorded call leaves the list.
class CallBookPage extends ConsumerStatefulWidget {
  const CallBookPage({super.key});

  @override
  ConsumerState<CallBookPage> createState() => _CallBookPageState();
}

class _CallBookPageState extends ConsumerState<CallBookPage> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(callBookControllerProvider.notifier).load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(callBookControllerProvider);
    final theme = Theme.of(context);
    final summary = view.book?.summary;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          Text('Call centre', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                key: const Key('call_tab_list'),
                label: const Text('To call'),
                selected: view.tab == 'list',
                onSelected: (_) =>
                    ref.read(callBookControllerProvider.notifier).setTab('list'),
              ),
              ChoiceChip(
                key: const Key('call_tab_day_log'),
                label: const Text('Who called'),
                selected: view.tab == 'day-log',
                onSelected: (_) =>
                    ref.read(callBookControllerProvider.notifier).setTab('day-log'),
              ),
            ],
          ),
          if (view.tab == 'day-log') ...[
            const SizedBox(height: 12),
            _DayCallLogPanel(view: view),
          ] else ...[
            const SizedBox(height: 8),
            TextField(
              key: const Key('call_book_search'),
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Name, phone, or code',
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onSubmitted: (value) =>
                  ref.read(callBookControllerProvider.notifier).setSearch(value),
              onChanged: (value) {
                if (value.trim().isEmpty) {
                  ref.read(callBookControllerProvider.notifier).setSearch('');
                }
              },
            ),
            if (view.locations.isNotEmpty) ...[
              const SizedBox(height: 8),
              _PlaceFilter(view: view),
            ],
            const SizedBox(height: 4),
            Text(
              'Copy the number and call on your phone. Then record what happened.',
              style: theme.textTheme.bodyMedium,
            ),
            if (summary != null) ...[
              const SizedBox(height: 12),
              Builder(
                builder: (context) {
                  final String line;
                  if (view.placeMode) {
                    line =
                        '${view.total} customers in this place, on any day. '
                        '${summary.calledToday} recorded today.';
                  } else {
                    final dayCounts = callDayPlanCounts(summary, view.weekday);
                    final ticker = callDayPlanTicker(
                      dayCounts,
                      includeCallable: true,
                    );
                    final recorded =
                        '${summary.calledToday} recorded today';
                    line = ticker.isEmpty
                        ? 'Recorded ${summary.called} of ${summary.callable}. '
                            '${view.total} still on this list. $recorded'
                        : '$ticker · $recorded';
                  }
                  return Text(
                    line,
                    key: const Key('call_book_summary'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  );
                },
              ),
              if (summary.missedLastWeek > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Missed last week: ${summary.missedLastWeek} · first priority this week',
                    key: const Key('call_missed_last_week'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.warning,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
            if (summary != null && !summary.isCallDay)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('The weekend shows who was missed. Recording opens again on Monday.'),
              ),
            if (summary != null && !view.placeMode) ...[
              const SizedBox(height: 12),
              Text(
                _dayHeader(summary, view.weekday),
                key: const Key('call_day_places'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final day in summary.days)
                    ChoiceChip(
                      key: Key('call_day_${day.weekday}'),
                      label: Text(
                        day.subCounties.isEmpty
                            ? '${callWeekdayLabel(day.weekday).substring(0, 3)} ${day.notCalled}'
                            : '${callWeekdayLabel(day.weekday).substring(0, 3)} · ${day.subCounties.first} ${day.notCalled}',
                      ),
                      selected: view.weekday == day.weekday,
                      onSelected: (_) => ref
                          .read(callBookControllerProvider.notifier)
                          .setWeekday(day.weekday),
                    ),
                ],
              ),
            ],
            if (view.loading && view.book == null)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (view.error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(view.error, style: TextStyle(color: theme.colorScheme.error)),
              ),
            if (!view.loading && view.rows.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  view.search.trim().isNotEmpty
                      ? 'No customer matches that search.'
                      : view.placeMode
                          ? 'Everyone in this place already has a result, or nobody here is on the list.'
                          : 'Everyone on this day already has a result, or the list is empty.',
                ),
              ),
            for (final row in view.rows)
              ListTile(
                key: Key('call_customer_${row.customerId}'),
                title: Text(row.name),
                subtitle: Text(_rowSubtitle(row, placeMode: view.placeMode)),
                trailing: row.blockedForMe
                    ? const Text('Blocked')
                    : row.callLaterDue
                        ? const Text('Due')
                        : row.missedLastWeek && !row.calledThisWeek
                            ? const Text('Priority', style: TextStyle(color: AppColors.warning))
                            : const Icon(Icons.chevron_right),
                onTap: summary == null || row.blockedForMe
                    ? null
                    : () => _openRecord(row, summary.isCallDay),
              ),
            if (view.total > 0) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton(
                    key: const Key('call_previous_page'),
                    onPressed: view.page <= 1
                        ? null
                        : () => ref.read(callBookControllerProvider.notifier).setPage(view.page - 1),
                    child: const Text('Previous page'),
                  ),
                  Expanded(
                    child: Text(
                      'Page ${view.page} of ${view.pageCount}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  OutlinedButton(
                    key: const Key('call_next_page'),
                    onPressed: view.page >= view.pageCount
                        ? null
                        : () => ref.read(callBookControllerProvider.notifier).setPage(view.page + 1),
                    child: const Text('Next page'),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  /// Opens the call form after this person reserves the customer.
  ///
  /// [row] is the selected customer. [markingOpen] is false on the weekend,
  /// when no reservation is taken. A customer already held by someone else
  /// is left on the list. A failed reservation shows the server message and
  /// does not open the form. Returns when the sheet closes.
  Future<void> _openRecord(CallBookRow row, bool markingOpen) async {
    if (row.blockedForMe) return;
    if (markingOpen) {
      final reserved = await ref.read(callBookApiProvider).hold(row.customerId);
      if (!mounted) return;
      if (reserved.isFailure) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${(reserved as Failure).error}')),
        );
        return;
      }
    }
    if (!mounted) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.92;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: _RecordSheet(
              row: row,
              markingOpen: markingOpen,
              claimedToday: markingOpen,
            ),
          ),
        );
      },
    );
    if (saved == true && mounted) {
      await ref.read(callBookControllerProvider.notifier).load();
    }
  }
}

class _RecordSheet extends ConsumerStatefulWidget {
  const _RecordSheet({
    required this.row,
    required this.markingOpen,
    this.claimedToday = false,
  });

  final CallBookRow row;
  final bool markingOpen;

  /// True after a successful same-day claim for this person.
  final bool claimedToday;

  @override
  ConsumerState<_RecordSheet> createState() => _RecordSheetState();
}

class _RecordSheetState extends ConsumerState<_RecordSheet> {
  String _outcome = 'called';
  final _notes = TextEditingController();
  String _date = '';
  String _time = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final row = widget.row;
    _notes.text = row.requestSummary.isNotEmpty
        ? row.requestSummary
        : row.previousSummary;
    if (row.outcome.isNotEmpty) {
      _outcome = row.outcome;
    }
    _date = row.followUpOn;
    final due = row.followUpAt;
    if (due.length >= 16 && due.contains('T')) {
      _time = due.substring(11, 16);
    }
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  /// Opens the calendar for the follow-up day.
  ///
  /// The day is today through 90 days ahead. Cancel leaves the current day.
  /// Stores `YYYY-MM-DD`. Does not save the call.
  Future<void> _pickFollowUpDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await pickCalendarDate(
      context,
      initial: DateTime.tryParse(_date) ?? today,
      first: today,
      last: today.add(const Duration(days: 90)),
    );
    if (picked == null || !mounted) return;
    setState(() => _date = formatIsoDate(picked));
  }

  /// Opens the clock for the time to call again.
  ///
  /// The dial is 00:00–23:59. Cancel leaves the current time. Stores `HH:MM`.
  /// Does not save the call.
  Future<void> _pickFollowUpTime() async {
    final parts = _time.split(':');
    final hour = parts.length == 2 ? int.tryParse(parts[0]) ?? 9 : 9;
    final minute = parts.length == 2 ? int.tryParse(parts[1]) ?? 0 : 0;
    final picked = await pickClockTime(
      context,
      initial: TimeOfDay(hour: hour.clamp(0, 23), minute: minute.clamp(0, 59)),
    );
    if (picked == null || !mounted) return;
    setState(() => _time = formatClock(picked));
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              children: [
                Text(row.name, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Text('Customer information', style: Theme.of(context).textTheme.titleSmall),
                _infoLine('Phone', row.phone),
                _infoLine('Location', row.place.isEmpty ? 'Not recorded' : row.place),
                _infoLine(
                  'Products of interest',
                  row.typicalGoods.isEmpty ? 'None recorded' : row.typicalGoods.join(', '),
                ),
                _infoLine(
                  'Last purchase',
                  row.lastPurchasedAt.isEmpty
                      ? 'No purchase yet'
                      : row.lastPurchasedAt.substring(
                          0,
                          row.lastPurchasedAt.length < 10 ? row.lastPurchasedAt.length : 10,
                        ),
                ),
                if (row.ownerName.isNotEmpty) _infoLine('Owner', row.ownerName),
                if (row.contactPerson.isNotEmpty) _infoLine('Person to ask for', row.contactPerson),
                if (row.address.isNotEmpty) _infoLine('Address', row.address),
                if (row.customerCode.isNotEmpty) _infoLine('Customer code', row.customerCode),
                if (row.email.isNotEmpty) _infoLine('Email', row.email),
                const SizedBox(height: 8),
                SelectableText(row.phone, key: const Key('call_phone')),
                if (row.callLaterDue)
                  const Text('The time to call again has been reached.'),
                if (row.missedLastWeek && !row.calledThisWeek)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Not called last week — first priority this week.',
                      key: Key('missed_last_week'),
                      style: TextStyle(
                        color: AppColors.warning,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (callerNamesLine(row.callersLastWeek).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Last week: ${callerNamesLine(row.callersLastWeek)}'),
                  ),
                if (callerNamesLine(row.callersThisWeek).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('This week: ${callerNamesLine(row.callersThisWeek)}'),
                  ),
                if (row.callerChanged)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      callerChangedLine(row),
                      style: const TextStyle(color: AppColors.warning),
                    ),
                  ),
                if (widget.claimedToday || row.heldByMe)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'You claimed this customer for today. Nobody else can call them until tomorrow.',
                      key: Key('day_claim_mine'),
                    ),
                  ),
                const SizedBox(height: 8),
                OutlinedButton(
                  key: const Key('call_copy_phone'),
                  onPressed: _copy,
                  child: const Text('Copy phone number'),
                ),
                if (!widget.markingOpen)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Recording opens again on Monday.'),
                  ),
                if (row.requestSummary.isNotEmpty && row.calledThisWeek)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      "This week's note: ${row.requestSummary}",
                      key: Key('call_current_note_${row.customerId}'),
                    ),
                  ),
                if (widget.markingOpen) ...[
                  const SizedBox(height: 8),
                  Text(
                    row.calledThisWeek ? 'Update call notes' : 'Record call outcome',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final item in const [
                        ('called', 'Called'),
                        ('ask_later', 'Call later'),
                        ('no_answer', 'No answer'),
                        ('unreachable', 'Unreachable'),
                      ])
                        ChoiceChip(
                          label: Text(item.$2),
                          selected: _outcome == item.$1,
                          onSelected: (_) => setState(() => _outcome = item.$1),
                        ),
                    ],
                  ),
                  notesField(
                    key: Key('call_notes_${row.customerId}'),
                    controller: _notes,
                    label: 'Notes',
                    maxLength: 500,
                  ),
                  ListTile(
                    key: Key('call_date_${row.customerId}'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Follow-up date'),
                    subtitle: Text(_date.isEmpty ? 'Open the calendar' : _date),
                    trailing: const Icon(Icons.calendar_month_outlined),
                    onTap: _pickFollowUpDate,
                  ),
                  if (_outcome == 'ask_later')
                    ListTile(
                      key: Key('call_time_${row.customerId}'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Time to call again'),
                      subtitle: Text(_time.isEmpty ? 'Open the clock' : _time),
                      trailing: const Icon(Icons.access_time),
                      onTap: _pickFollowUpTime,
                    ),
                ],
              ],
            ),
          ),
          if (widget.markingOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('call_save'),
                  onPressed: _saving ? null : _save,
                  child: Text(
                    _saving
                        ? 'Saving…'
                        : (widget.row.calledThisWeek ? 'Update notes' : 'Save record'),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _copy() async {
    final result = await ref.read(callBookApiProvider).hold(widget.row.customerId);
    if (!mounted) return;
    if (result.isFailure) {
      _toast('${(result as Failure).error}');
      return;
    }
    await Clipboard.setData(ClipboardData(text: widget.row.phone));
    if (!mounted) return;
    _toast(
      'Number copied. You claimed this customer for today. Call from your phone, then record the result.',
    );
  }

  Future<void> _save() async {
    if (_outcome == 'ask_later' && !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(_time)) {
      _toast('Choose the time to call again.');
      return;
    }
    setState(() => _saving = true);
    final result = await ref.read(callBookApiProvider).mark(
          customerId: widget.row.customerId,
          outcome: _outcome,
          summary: _notes.text.trim(),
          followUpOn: _date,
          followUpTime: _outcome == 'ask_later' ? _time : '',
        );
    if (!mounted) return;
    setState(() => _saving = false);
    if (result.isFailure) {
      _toast('${(result as Failure).error}');
      return;
    }
    Navigator.of(context).pop(true);
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}

/// One labelled fact in the customer information block.
///
/// [label] is the field name, at most 40 characters. [value] is the stored
/// text, at most 300 characters. Returns the line.
Widget _infoLine(String label, String value) {
  return Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text('$label: $value'),
  );
}

/// Who called on a chosen Nairobi calendar day.
class _DayCallLogPanel extends ConsumerWidget {
  const _DayCallLogPanel({required this.view});

  final CallBookView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final log = view.dayLog;
    return Column(
      key: const Key('call_day_log'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Who called on a day. Phone numbers stay off this list.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Day',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                child: InkWell(
                  key: const Key('call_day_log_date'),
                  onTap: () async {
                    final now = DateTime.now();
                    final initial = DateTime.tryParse(view.dayLogDate) ?? now;
                    final picked = await pickCalendarDate(
                      context,
                      initial: initial,
                      first: DateTime(now.year - 2),
                      last: now,
                    );
                    if (picked == null) return;
                    await ref
                        .read(callBookControllerProvider.notifier)
                        .setDayLogDate(formatIsoDate(picked));
                  },
                  child: Text(
                    view.dayLogDate.isEmpty ? 'Today' : view.dayLogDate,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: view.dayLogLoading
                  ? null
                  : () => ref.read(callBookControllerProvider.notifier).loadDayLog(),
              child: Text(view.dayLogLoading ? 'Loading…' : 'Refresh'),
            ),
          ],
        ),
        if (log != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '${log.count} called that day',
              key: const Key('call_day_log_count'),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (view.dayLogError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              view.dayLogError,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        if (log != null && log.callers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Callers that day: ${log.callers.join(', ')}',
              key: const Key('call_day_log_callers'),
            ),
          ),
        if (view.dayLogLoading && log == null)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (!view.dayLogLoading && (log?.results.isEmpty ?? true) && view.dayLogError.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Text('No calls recorded on this day.'),
          ),
        for (final entry in log?.results ?? const <CallDayLogEntry>[])
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(entry.name),
            subtitle: Text(
              [
                entry.calledBy,
                callOutcomeLabel(entry.outcome),
                if (entry.calledAt.length >= 16) entry.calledAt.substring(11, 16),
              ].where((part) => part.isNotEmpty).join(' · '),
            ),
          ),
      ],
    );
  }
}

/// Day name plus the sub-counties on that day's list.
///
/// [weekday] is 0–4. At most 8 names are shown. A longer list adds a count.
String _dayHeader(CallBookSummary summary, int weekday) {
  CallDayCount? day;
  for (final item in summary.days) {
    if (item.weekday == weekday) {
      day = item;
      break;
    }
  }
  final name = callWeekdayLabel(weekday);
  if (day == null || day.subCounties.isEmpty) {
    return name.isEmpty ? 'Call list' : name;
  }
  final shown = day.subCounties.take(8).join(', ');
  final extra = day.subCounties.length - 8;
  final places = extra > 0 ? '$shown +$extra more' : shown;
  return name.isEmpty ? places : '$name · $places';
}

/// Second line of a customer tile on the call list.
///
/// [row] is a call-book row. [placeMode] true puts the scheduled weekday in
/// front of the place, because the list then spans every day. Never includes
/// a phone number.
String _rowSubtitle(CallBookRow row, {required bool placeMode}) {
  if (row.blockedForMe) {
    return dayClaimBlockedLine(heldBy: row.heldBy, heldByMe: false);
  }
  if (row.missedLastWeek && !row.calledThisWeek) {
    return 'Missed last week · first priority';
  }
  if (row.place.isEmpty) return 'Open to record the call';
  if (placeMode) return '${callWeekdayLabel(row.weekday)} · ${row.place}';
  return row.place;
}

/// County and sub-county pickers for the place filter.
///
/// [view] supplies the chosen place and the server's list of places. Choosing
/// a county clears the sub-county, and the sub-county picker stays off until a
/// county is chosen. Only names are shown here, never a phone number.
class _PlaceFilter extends ConsumerWidget {
  const _PlaceFilter({required this.view});

  final CallBookView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final notifier = ref.read(callBookControllerProvider.notifier);
    final counties = view.locations.map((item) => item.county).toList();
    final countyValue = counties.contains(view.county) ? view.county : '';
    final subs = subCountiesFor(view.locations, view.county);
    final subValue = subs.contains(view.subCounty) ? view.subCounty : '';
    final wards = wardsFor(view.locations, view.county, view.subCounty);
    final wardValue = wards.contains(view.ward) ? view.ward : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'County',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const Key('call_county'),
                    isExpanded: true,
                    value: countyValue,
                    items: [
                      const DropdownMenuItem(value: '', child: Text('All counties')),
                      for (final name in counties)
                        DropdownMenuItem(value: name, child: Text(name)),
                    ],
                    onChanged: (value) => notifier.setCounty(value ?? ''),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Sub-county',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const Key('call_sub_county'),
                    isExpanded: true,
                    value: subValue,
                    items: [
                      const DropdownMenuItem(value: '', child: Text('All sub-counties')),
                      for (final name in subs)
                        DropdownMenuItem(value: name, child: Text(name)),
                    ],
                    onChanged: view.county.isEmpty
                        ? null
                        : (value) => notifier.setSubCounty(value ?? ''),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        InputDecorator(
          decoration: const InputDecoration(
            labelText: 'Ward',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const Key('call_ward'),
              isExpanded: true,
              value: wardValue,
              items: [
                const DropdownMenuItem(value: '', child: Text('All wards')),
                for (final name in wards)
                  DropdownMenuItem(value: name, child: Text(name)),
              ],
              onChanged: view.subCounty.isEmpty
                  ? null
                  : (value) => notifier.setWard(value ?? ''),
            ),
          ),
        ),
        if (view.placeMode)
          Row(
            children: [
              Expanded(
                child: Text(
                  'Showing ${callPlaceLabel(view.county, view.subCounty, view.ward)} from every day.',
                  key: const Key('call_place_label'),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              TextButton(
                key: const Key('call_place_clear'),
                onPressed: () => notifier.setCounty(''),
                child: const Text('All places'),
              ),
            ],
          ),
      ],
    );
  }
}
