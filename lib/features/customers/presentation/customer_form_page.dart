import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../design_system/chrome/cb_sticky_action_bar.dart';
import '../../../design_system/chrome/cb_surface_card.dart';
import '../../../design_system/states/async_states.dart';
import '../../pos/application/pos_controllers.dart';
import '../application/customers_controllers.dart';
import '../domain/customer.dart';
import 'kenya_location_fields.dart';
import '../../../core/validation/field_types.dart';

class CustomerFormPage extends ConsumerStatefulWidget {
  const CustomerFormPage({
    super.key,
    this.customerId,
    this.returnToPos = false,
    this.returnCustomer = false,
    this.initialName,
  });

  final int? customerId;
  final bool returnToPos;

  /// When true, pop with the created [CustomerSummary] instead of navigating away.
  final bool returnCustomer;

  /// Prefill duka name when opening from POS search.
  final String? initialName;

  @override
  ConsumerState<CustomerFormPage> createState() => _CustomerFormPageState();
}

class _CustomerFormPageState extends ConsumerState<CustomerFormPage> {
  final _name = TextEditingController();
  final _ownerName = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _landmark = TextEditingController();
  // Blank until the user picks — do not pre-fill Landimawe/Starehe/Nairobi.
  String _county = '';
  String _subCounty = '';
  String _ward = '';
  final _contactPerson = TextEditingController();
  final _nameFocus = FocusNode();
  final _errorKey = GlobalKey();
  final List<TextEditingController> _goods = [TextEditingController()];
  bool _saving = false;
  bool _locating = false;
  String? _error;
  bool _seeded = false;
  bool _locationPromptShown = false;
  /// Null until user chooses snap / skip on create; edit starts as skipped.
  bool? _locationSkipped;
  /// `male` / `female` / null when unset (legacy edits may stay blank).
  String? _gender;
  double? _latitude;
  double? _longitude;
  double? _locationAccuracy;

  bool get _isEdit => widget.customerId != null;

  bool get _hasLocationPing => _latitude != null && _longitude != null;

  @override
  void initState() {
    super.initState();
    if (!_isEdit) {
      final seedName = widget.initialName?.trim() ?? '';
      if (seedName.isNotEmpty) _name.text = seedName;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _nameFocus.requestFocus();
      });
    } else {
      _locationSkipped = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isEdit ||
        _locationPromptShown ||
        !ref.read(customerFormAutoSnapLocationProvider)) {
      return;
    }
    _locationPromptShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _askLocationChoice();
    });
  }

  Future<void> _askLocationChoice() async {
    if (!mounted || _hasLocationPing || _locationSkipped == true) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Add location for this duka?',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'GPS helps deliveries find the shop. You can skip and add it later.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.mutedForeground,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  key: const Key('customer_location_choice_snap'),
                  onPressed: () => Navigator.pop(ctx, 'snap'),
                  icon: const Icon(Icons.my_location),
                  label: const Text('Snap location now'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  key: const Key('customer_location_choice_skip'),
                  onPressed: () => Navigator.pop(ctx, 'skip'),
                  child: const Text('Skip for now'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    if (choice == 'snap') {
      setState(() => _locationSkipped = false);
      await _snapLocation(showErrors: true);
    } else {
      // Dismiss or explicit skip — location stays optional.
      setState(() => _locationSkipped = true);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _ownerName.dispose();
    _phone.dispose();
    _email.dispose();
    _landmark.dispose();
    _contactPerson.dispose();
    _nameFocus.dispose();
    for (final controller in _goods) {
      controller.dispose();
    }
    super.dispose();
  }

  void _replaceGoods(List<String> values) {
    for (final controller in _goods) {
      controller.dispose();
    }
    _goods
      ..clear()
      ..addAll(
        values.isEmpty
            ? [TextEditingController()]
            : [for (final value in values) TextEditingController(text: value)],
      );
  }

  void _addGood() {
    setState(() => _goods.add(TextEditingController()));
  }

  void _removeGood(int index) {
    setState(() {
      if (_goods.length == 1) {
        _goods.first.clear();
        return;
      }
      _goods[index].dispose();
      _goods.removeAt(index);
    });
  }

  void _seedFromDetail(CustomerDetail detail) {
    if (_seeded) return;
    _seeded = true;
    _name.text = detail.name;
    _ownerName.text = detail.ownerName ?? '';
    _gender = detail.gender;
    _phone.text = detail.phone ?? '';
    _email.text = detail.email ?? '';
    _county =
        detail.county?.trim().isNotEmpty == true
            ? detail.county!.trim()
            : (detail.city?.trim().isNotEmpty == true
                ? detail.city!.trim()
                : '');
    _subCounty =
        detail.subCounty?.trim().isNotEmpty == true
            ? detail.subCounty!.trim()
            : '';
    _ward =
        detail.ward?.trim().isNotEmpty == true
            ? detail.ward!.trim()
            : '';
    _landmark.text = detail.address ?? '';
    _contactPerson.text = detail.contactPerson ?? '';
    _latitude = detail.latitude;
    _longitude = detail.longitude;
    _locationAccuracy = detail.locationAccuracy;
    // Existing pin is live — not "skipped". User can still Snap again.
    if (_hasLocationPing) {
      _locationSkipped = false;
    }
    _replaceGoods(detail.typicalGoods);
  }

  Future<void> _snapLocation({bool showErrors = true}) async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (!mounted) return;
        if (showErrors) {
          setState(
            () => _error =
                'Allow location access so we can pin this duka for deliveries.',
          );
        }
        return;
      }
      final serviceOn = await Geolocator.isLocationServiceEnabled();
      if (!serviceOn) {
        if (!mounted) return;
        if (showErrors) {
          setState(
            () => _error = 'Turn on location services, then snap again.',
          );
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (!mounted) return;
      setState(() {
        _latitude = pos.latitude;
        _longitude = pos.longitude;
        _locationAccuracy = pos.accuracy;
        if (_error != null &&
            _error!.toLowerCase().contains('location')) {
          _error = null;
        }
      });
    } on Object catch (e) {
      if (!mounted) return;
      if (showErrors) {
        setState(() => _error = 'Could not snap location: $e');
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Duka name is required.');
      _nameFocus.requestFocus();
      return;
    }
    if (name.length < 2) {
      setState(
        () => _error =
            'Duka name must be at least 2 characters, e.g. Wambua Hardware',
      );
      _nameFocus.requestFocus();
      return;
    }
    // Gender stays optional until the released app build always shows the field.
    final phoneErr = phoneValidationMessage(_phone.text);
    if (phoneErr != null) {
      setState(() => _error = phoneErr);
      return;
    }
    final emailErr = emailValidationMessage(_email.text);
    if (emailErr != null) {
      setState(() => _error = emailErr);
      return;
    }
    if (_county.trim().isEmpty) {
      setState(() => _error = 'Select a county.');
      return;
    }
    if (_subCounty.trim().isEmpty) {
      setState(() => _error = 'Select a sub-county.');
      return;
    }
    if (_ward.trim().isEmpty) {
      setState(() => _error = 'Select a ward.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final draft = CustomerDraft(
      name: name,
      ownerName: _ownerName.text,
      gender: _gender ?? '',
      phone: _phone.text,
      email: _email.text,
      city: _county,
      county: _county,
      subCounty: _subCounty,
      ward: _ward,
      address: _landmark.text,
      contactPerson: _contactPerson.text,
      typicalGoods: [for (final c in _goods) c.text],
      latitude: _latitude,
      longitude: _longitude,
      locationAccuracy: _locationAccuracy,
    );
    final api = ref.read(customersApiProvider);
    final result = _isEdit
        ? await api.update(widget.customerId!, draft)
        : await api.create(draft);
    if (!mounted) return;
    result.when(
      success: (customer) {
        setState(() => _saving = false);
        if (widget.returnCustomer) {
          Navigator.of(context).pop(customer);
        } else if (widget.returnToPos) {
          ref
              .read(cartControllerProvider.notifier)
              .attachCustomer(id: customer.id, name: customer.name);
          context.go(AppRoutes.pos);
        } else if (_isEdit) {
          context.pop();
        } else {
          context.go(AppRoutes.customerDetail(customer.id));
        }
      },
      failure: (e, _) {
        setState(() {
          _saving = false;
          _error = e.toString();
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _errorKey.currentContext == null) return;
          Scrollable.ensureVisible(
            _errorKey.currentContext!,
            alignment: 0.05,
            duration: const Duration(milliseconds: 220),
          );
        });
      },
    );
  }

  Widget _sectionLabel(ThemeData theme, String label, {String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(
        TextSpan(
          text: label,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.mutedForeground,
          ),
          children: [
            if (hint != null)
              TextSpan(
                text: ' $hint',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w400,
                  color: AppColors.mutedForeground,
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = _isEdit ? 'Edit duka' : 'Register duka';

    if (_isEdit) {
      final state = ref.watch(customerDetailProvider(widget.customerId!));
      if (state.detail != null) {
        _seedFromDetail(state.detail!);
      } else if (state.loading) {
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(title: Text(title)),
          body: const LoadingState(),
        );
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(title: Text(title)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CbSurfaceCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppColors.accentSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.storefront_outlined,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _isEdit
                                    ? 'Update duka details'
                                    : 'Register a duka',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Duka name is required. Phone helps you find them later on visits and POS.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: AppColors.mutedForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_error != null) ...[
                    KeyedSubtree(
                      key: _errorKey,
                      child: Text(
                        _error!,
                        key: const Key('customer_form_error'),
                        style: const TextStyle(color: AppColors.destructive),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _sectionLabel(theme, 'Basics'),
                  TextField(
                    key: const Key('customer_form_name'),
                    controller: _name,
                    focusNode: _nameFocus,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Duka name',
                      hintText: 'e.g. Wambua Hardware',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.storefront_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('customer_form_owner_name'),
                    controller: _ownerName,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: "Owner's name",
                      hintText: 'e.g. Jane Wambua',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Gender (optional)',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    key: const Key('customer_form_gender'),
                    segments: const [
                      ButtonSegment(value: 'male', label: Text('Male')),
                      ButtonSegment(value: 'female', label: Text('Female')),
                    ],
                    emptySelectionAllowed: true,
                    multiSelectionEnabled: false,
                    selected: {
                      if (_gender == 'male' || _gender == 'female') _gender!,
                    },
                    onSelectionChanged: (next) {
                      setState(() {
                        _gender = next.isEmpty ? null : next.first;
                        _error = null;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('customer_form_phone'),
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[\d+\s-]')),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Phone',
                      hintText: 'e.g. 0712 345 678',
                      helperText:
                          'With a phone, they get a short welcome SMS from Omuwenga.',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _sectionLabel(
                    theme,
                    'Location ping',
                    hint: '(optional)',
                  ),
                  _LocationPingCard(
                    locating: _locating,
                    latitude: _latitude,
                    longitude: _longitude,
                    accuracy: _locationAccuracy,
                    skipped: _locationSkipped == true && !_hasLocationPing,
                    onSnap: _saving
                        ? null
                        : () {
                            setState(() => _locationSkipped = false);
                            _snapLocation();
                          },
                    onSkip: _saving || _hasLocationPing
                        ? null
                        : () => setState(() => _locationSkipped = true),
                  ),
                  const SizedBox(height: 20),
                  _sectionLabel(theme, 'Other details', hint: '(optional)'),
                  TextField(
                    key: const Key('customer_form_email'),
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      hintText: kEmailExample,
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  KenyaLocationFields(
                    county: _county,
                    subCounty: _subCounty,
                    ward: _ward,
                    onCountyChanged: (value) =>
                        setState(() => _county = value),
                    onSubCountyChanged: (value) =>
                        setState(() => _subCounty = value),
                    onWardChanged: (value) => setState(() => _ward = value),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('customer_form_landmark'),
                    controller: _landmark,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Location name',
                      hintText:
                          'Estate, market, or area — e.g. Gikomba, Pipeline',
                      helperText:
                          'Optional. County / sub-county / ward selection stays above.',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.place_outlined),
                    ),
                  ),
                  const SizedBox(height: 20),
                  _sectionLabel(theme, 'Notes'),
                  TextField(
                    key: const Key('customer_form_contact_person'),
                    controller: _contactPerson,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Contact person',
                      hintText: 'Who to ask for, if not the owner',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                  ),
                  const SizedBox(height: 20),
                  _sectionLabel(
                    theme,
                    'Goods they buy most',
                    hint: '(optional)',
                  ),
                  for (var i = 0; i < _goods.length; i++) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            key: Key('customer_form_good_$i'),
                            controller: _goods[i],
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Good',
                              hintText: 'e.g. Cement 50kg',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        IconButton(
                          key: Key('customer_form_remove_good_$i'),
                          onPressed: () => _removeGood(i),
                          icon: const Icon(Icons.remove_circle_outline),
                          tooltip: 'Remove good',
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const Key('customer_form_add_good'),
                      onPressed: _addGood,
                      icon: const Icon(Icons.add),
                      label: const Text('Add another good'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          CbStickyActionBar(
            primaryKey: const Key('customer_form_save'),
            primaryLabel: _saving
                ? 'Saving…'
                : (_isEdit ? 'Save duka' : 'Register duka'),
            onPrimary: _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}

class _LocationPingCard extends StatelessWidget {
  const _LocationPingCard({
    required this.locating,
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.onSnap,
    this.onSkip,
    this.skipped = false,
  });

  final bool locating;
  final double? latitude;
  final double? longitude;
  final double? accuracy;
  final VoidCallback? onSnap;
  final VoidCallback? onSkip;
  final bool skipped;

  bool get _hasPing => latitude != null && longitude != null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final coords = _hasPing
        ? '${latitude!.toStringAsFixed(5)}, ${longitude!.toStringAsFixed(5)}'
        : null;
    final accuracyLabel = accuracy == null
        ? null
        : '±${accuracy!.round()} m';

    final String title;
    final String subtitle;
    if (_hasPing) {
      title = 'Location captured';
      subtitle = [coords, accuracyLabel].whereType<String>().join(' · ');
    } else if (skipped) {
      title = 'Location skipped';
      subtitle = 'You can snap GPS later so deliveries know where to stop.';
    } else {
      title = 'Location optional';
      subtitle = 'Snap GPS so deliveries know where to stop — or skip for now.';
    }

    return Material(
      color: AppColors.secondary,
      borderRadius: BorderRadius.circular(AppColors.radiusSm),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  _hasPing
                      ? Icons.location_on
                      : (skipped
                          ? Icons.location_off_outlined
                          : Icons.location_searching),
                  color: _hasPing
                      ? AppColors.brandGreen
                      : AppColors.mutedForeground,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              key: const Key('customer_form_snap_location'),
              onPressed: locating ? null : onSnap,
              icon: locating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(_hasPing ? Icons.refresh : Icons.my_location),
              label: Text(
                locating
                    ? 'Snapping…'
                    : (_hasPing ? 'Snap again' : 'Snap location'),
              ),
            ),
            if (!_hasPing && onSkip != null) ...[
              const SizedBox(height: 8),
              TextButton(
                key: const Key('customer_form_skip_location'),
                onPressed: locating ? null : onSkip,
                child: Text(skipped ? 'Skipped' : 'Skip location'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
