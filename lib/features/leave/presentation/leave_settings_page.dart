import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../design_system/design_system.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/persona.dart';
import '../application/leave_controller.dart';

/// Leave settings — shop allowance and per-person overrides only.
class LeaveSettingsPage extends ConsumerStatefulWidget {
  const LeaveSettingsPage({super.key});

  @override
  ConsumerState<LeaveSettingsPage> createState() => _LeaveSettingsPageState();
}

class _LeaveSettingsPageState extends ConsumerState<LeaveSettingsPage> {
  final _shopCtrl = TextEditingController();
  final _personDaysCtrl = TextEditingController();
  int? _personId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref.read(leaveSettingsProvider.notifier).load();
      final config = ref.read(leaveSettingsProvider).config;
      if (config != null && mounted) {
        _shopCtrl.text = '${config.shopDays}';
      }
    });
  }

  @override
  void dispose() {
    _shopCtrl.dispose();
    _personDaysCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authControllerProvider).session;
    final canConfigure = session != null &&
        sessionIsAdminOrSuperAdmin(
          profile: session.profile,
          isSuperuser: session.user.isSuperuser,
        );
    final state = ref.watch(leaveSettingsProvider);
    final theme = Theme.of(context);

    if (!canConfigure) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: const Text('Leave settings')),
        body: EmptyState(
          title: 'You cannot change leave rules',
          message: 'Only an Admin or Super Admin can open leave settings.',
          primaryLabel: 'Back to leave',
          onPrimary: () => context.go(AppRoutes.leave),
        ),
      );
    }

    final people = state.config?.people ?? const [];

    return Scaffold(
      key: const Key('leave_settings_page'),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Leave settings'),
        actions: [
          TextButton(
            onPressed: () => context.go(AppRoutes.leave),
            child: const Text('Requests'),
          ),
        ],
      ),
      body: state.loading && state.config == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Text(
                  'Rules for this store',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.mutedForeground,
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  key: const Key('leave_settings_shop'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Monthly day-off allowance',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Shop default for everyone without a personal override.',
                          style: TextStyle(color: AppColors.mutedForeground),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const Key('leave_shop_days'),
                          controller: _shopCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Days off each month for everyone',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        CbPrimaryButton(
                          key: const Key('leave_save_shop'),
                          label: state.saving ? 'Saving…' : 'Save',
                          onPressed: state.saving
                              ? null
                              : () async {
                                  final days = int.tryParse(_shopCtrl.text.trim());
                                  if (days == null || days < 0 || days > 31) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Enter a whole number from 0 to 31.',
                                        ),
                                      ),
                                    );
                                    return;
                                  }
                                  final err = await ref
                                      .read(leaveSettingsProvider.notifier)
                                      .saveShopDays(days);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        err ?? 'The shop number was saved.',
                                      ),
                                    ),
                                  );
                                },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  key: const Key('leave_settings_people'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Per-person overrides',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<int>(
                          key: const Key('leave_person_pick'),
                          // ignore: deprecated_member_use
                          value: _personId,
                          decoration: const InputDecoration(
                            labelText: 'One person',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (final person in people)
                              DropdownMenuItem(
                                value: person.id,
                                child: Text(
                                  '${person.name} (${person.effective}'
                                  '${person.monthlyLeaveDays != null ? ', custom' : ''})',
                                ),
                              ),
                          ],
                          onChanged: (id) {
                            setState(() {
                              _personId = id;
                              final hit = people
                                  .where((p) => p.id == id)
                                  .firstOrNull;
                              _personDaysCtrl.text =
                                  hit?.monthlyLeaveDays?.toString() ?? '';
                            });
                          },
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('leave_person_days'),
                          controller: _personDaysCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Their days',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                key: const Key('leave_save_person'),
                                onPressed: _personId == null || state.saving
                                    ? null
                                    : () async {
                                        final raw = _personDaysCtrl.text.trim();
                                        final days = raw.isEmpty
                                            ? null
                                            : int.tryParse(raw);
                                        if (raw.isNotEmpty &&
                                            (days == null ||
                                                days < 0 ||
                                                days > 31)) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Enter 0–31 or leave blank to clear.',
                                              ),
                                            ),
                                          );
                                          return;
                                        }
                                        final err = await ref
                                            .read(leaveSettingsProvider.notifier)
                                            .savePersonDays(_personId!, days);
                                        if (!context.mounted) return;
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              err ??
                                                  'That person’s number was saved.',
                                            ),
                                          ),
                                        );
                                      },
                                child: const Text('Save for this person'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              key: const Key('leave_clear_override'),
                              onPressed: _personId == null || state.saving
                                  ? null
                                  : () async {
                                      final err = await ref
                                          .read(leaveSettingsProvider.notifier)
                                          .savePersonDays(_personId!, null);
                                      if (!context.mounted) return;
                                      setState(() => _personDaysCtrl.clear());
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            err ?? 'Override cleared.',
                                          ),
                                        ),
                                      );
                                    },
                              child: const Text('Clear'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'How leave works',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'One day off or one sick day per request. Staff ask a manager; managers ask a director.',
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'A decline must include a note to staff. Notes stay on the leave day forever.',
                        ),
                      ],
                    ),
                  ),
                ),
                if (state.error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    state.error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
