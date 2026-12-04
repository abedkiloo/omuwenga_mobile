import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../design_system/buttons/cb_primary_button.dart';
import '../../auth/application/auth_controller.dart';
import '../application/daily_notes_controllers.dart';
import '../domain/approval_return.dart';
import '../domain/daily_note.dart';

class StickyNotesGate extends ConsumerStatefulWidget {
  const StickyNotesGate({super.key});

  @override
  ConsumerState<StickyNotesGate> createState() => _StickyNotesGateState();
}

class _StickyNotesGateState extends ConsumerState<StickyNotesGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ref.read(authControllerProvider).isAuthenticated) {
        ref.read(stickyNotesGateProvider.notifier).load();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authControllerProvider, (prev, next) {
      if (next.isAuthenticated && !(prev?.isAuthenticated ?? false)) {
        ref.read(stickyNotesGateProvider.notifier).load();
      }
      if (!next.isAuthenticated) {
        ref.read(stickyNotesGateProvider.notifier).reset();
      }
    });

    final auth = ref.watch(authControllerProvider);
    if (!auth.isAuthenticated) return const SizedBox.shrink();
    final state = ref.watch(stickyNotesGateProvider);
    if (state.loading || !state.shouldShow) return const SizedBox.shrink();

    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;
    final notes = state.openNotes;
    final blocking = state.isBlocking;
    final returnedEditOpen = notes.any((n) => n.requiresEditFix);

    return Positioned.fill(
      child: Material(
        color: const Color(0xB80F1F33),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 420, maxHeight: maxHeight),
              child: Container(
                key: const Key('sticky_notes_gate'),
                margin: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xFFFCFDFE),
                      AppColors.surface,
                      Color(0xFFF3F7FB),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(AppColors.radius),
                  border: Border.all(color: AppColors.border),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x590D2C54),
                      blurRadius: 40,
                      offset: Offset(0, 18),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            blocking
                                ? (returnedEditOpen
                                    ? 'Returned item — open and send back'
                                    : 'Notes that must be ticked')
                                : 'Notes for you',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            blocking
                                ? (returnedEditOpen
                                    ? 'The manager left a comment. Open the item, update it, then send it back for approval. Ticking this note is not enough.'
                                    : 'Tick each must-tick note before you continue. You cannot use the rest of the system until these are sorted.')
                                : 'These notes were assigned to you. Read them, tick them if you are done, or continue.',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                              color: AppColors.mutedForeground,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        children: [
                          for (final note in notes)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Material(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(14),
                                clipBehavior: Clip.antiAlias,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: note.isSticky
                                          ? AppColors.secondary
                                              .withValues(alpha: 0.45)
                                          : AppColors.border,
                                    ),
                                  ),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      border: Border(
                                        left: BorderSide(
                                          width: 3.5,
                                          color: note.isSticky
                                              ? AppColors.secondary
                                              : AppColors.primary
                                                  .withValues(alpha: 0.35),
                                        ),
                                      ),
                                    ),
                                    child: note.requiresEditFix
                                        ? ListTile(
                                            key: Key(
                                              'sticky_gate_open_sale_${note.id}',
                                            ),
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            title: Text(
                                              note.title.isEmpty
                                                  ? note.kindLabel
                                                  : note.title,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            subtitle: Text(
                                              [
                                                notePreviewText(
                                                  note.content,
                                                  maxLen: 90,
                                                ),
                                                if (carriedOverLabel(
                                                  note.daysCarriedOver,
                                                ).isNotEmpty)
                                                  carriedOverLabel(
                                                    note.daysCarriedOver,
                                                  ),
                                              ]
                                                  .where(
                                                    (s) => s.trim().isNotEmpty,
                                                  )
                                                  .join('\n'),
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            trailing: FilledButton(
                                              onPressed: () {
                                                final path = rejectionFixPath(
                                                  content: note.content,
                                                  title: note.title,
                                                );
                                                ref
                                                    .read(
                                                      stickyNotesGateProvider
                                                          .notifier,
                                                    )
                                                    .releaseForFix(note.id);
                                                if (path != null) {
                                                  context.go(path);
                                                }
                                              },
                                              child: Text(
                                                note.requiresDebtCollectionFix
                                                    ? 'Fix collection'
                                                    : 'Open sale',
                                              ),
                                            ),
                                          )
                                        : CheckboxListTile(
                                            key: Key(
                                              'sticky_gate_tick_${note.id}',
                                            ),
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            value: note.isDone,
                                            title: Text(
                                              note.title.isEmpty
                                                  ? (note.isSticky
                                                      ? 'Sticky note'
                                                      : 'Note')
                                                  : note.title,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            subtitle: Text(
                                              [
                                                notePreviewText(
                                                  note.content,
                                                  maxLen: 90,
                                                ),
                                                if (carriedOverLabel(
                                                  note.daysCarriedOver,
                                                ).isNotEmpty)
                                                  carriedOverLabel(
                                                    note.daysCarriedOver,
                                                  ),
                                              ]
                                                  .where(
                                                    (s) => s.trim().isNotEmpty,
                                                  )
                                                  .join('\n'),
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            onChanged: state.acting
                                                ? null
                                                : (_) => ref
                                                    .read(
                                                      stickyNotesGateProvider
                                                          .notifier,
                                                    )
                                                    .tick(note.id),
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          if (state.error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                state.error!,
                                style: const TextStyle(
                                  color: AppColors.destructive,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CbPrimaryButton(
                            key: const Key('sticky_gate_refresh'),
                            label: 'Refresh',
                            onPressed: () =>
                                ref.read(stickyNotesGateProvider.notifier).load(),
                          ),
                          if (!blocking)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: FilledButton(
                                key: const Key('sticky_gate_continue'),
                                onPressed: () => ref
                                    .read(stickyNotesGateProvider.notifier)
                                    .dismissGeneral(),
                                child: const Text('Continue'),
                              ),
                            ),
                          TextButton(
                            key: const Key('sticky_gate_sign_out'),
                            onPressed: () =>
                                ref.read(authControllerProvider.notifier).logout(),
                            child: const Text('Sign out'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
