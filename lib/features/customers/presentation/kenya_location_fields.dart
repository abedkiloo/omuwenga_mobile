import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/customers_controllers.dart';
import '../domain/kenya_admin_units.dart';
import 'location_search_field.dart';

class KenyaLocationFields extends ConsumerWidget {
  const KenyaLocationFields({
    super.key,
    required this.county,
    required this.subCounty,
    required this.ward,
    required this.onCountyChanged,
    required this.onSubCountyChanged,
    required this.onWardChanged,
  });

  final String county;
  final String subCounty;
  final String ward;
  final ValueChanged<String> onCountyChanged;
  final ValueChanged<String> onSubCountyChanged;
  final ValueChanged<String> onWardChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unitsAsync = ref.watch(kenyaAdminUnitsProvider);
    final fallbackUnits = KenyaAdminUnits(
      counties: const {},
      defaults: KenyaLocationDefaults.fallback,
    );
    return unitsAsync.when(
      loading: () => _Fields(
        county: county,
        subCounty: subCounty,
        ward: ward,
        units: fallbackUnits,
        onCountyChanged: onCountyChanged,
        onSubCountyChanged: onSubCountyChanged,
        onWardChanged: onWardChanged,
      ),
      error: (_, __) => _Fields(
        county: county,
        subCounty: subCounty,
        ward: ward,
        units: fallbackUnits,
        onCountyChanged: onCountyChanged,
        onSubCountyChanged: onSubCountyChanged,
        onWardChanged: onWardChanged,
      ),
      data: (units) => _Fields(
        county: county,
        subCounty: subCounty,
        ward: ward,
        units: units,
        onCountyChanged: onCountyChanged,
        onSubCountyChanged: onSubCountyChanged,
        onWardChanged: onWardChanged,
      ),
    );
  }
}

class _Fields extends StatelessWidget {
  const _Fields({
    required this.county,
    required this.subCounty,
    required this.ward,
    required this.units,
    required this.onCountyChanged,
    required this.onSubCountyChanged,
    required this.onWardChanged,
  });

  final String county;
  final String subCounty;
  final String ward;
  final KenyaAdminUnits units;
  final ValueChanged<String> onCountyChanged;
  final ValueChanged<String> onSubCountyChanged;
  final ValueChanged<String> onWardChanged;

  @override
  Widget build(BuildContext context) {
    final counties = units.sortedCounties();
    // Blank stays blank; only clear invalid non-empty picks (never force first/Landimawe).
    final effectiveCounty = county.trim().isEmpty
        ? ''
        : (counties.contains(county) ? county : '');
    final subCounties =
        effectiveCounty.isEmpty ? const <String>[] : units.subCountiesFor(effectiveCounty);
    final effectiveSub = subCounty.trim().isEmpty
        ? ''
        : (subCounties.contains(subCounty) ? subCounty : '');
    final wards = effectiveCounty.isEmpty || effectiveSub.isEmpty
        ? const <String>[]
        : units.wardsFor(effectiveCounty, effectiveSub);
    final effectiveWard = ward.trim().isEmpty
        ? ''
        : (wards.contains(ward) ? ward : '');

    // Align parent state when a stored value is not in the catalog.
    if (counties.isNotEmpty && county.trim().isNotEmpty && effectiveCounty != county) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onCountyChanged(effectiveCounty);
        onSubCountyChanged('');
        onWardChanged('');
      });
    } else if (subCounty.trim().isNotEmpty && effectiveSub != subCounty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onSubCountyChanged(effectiveSub);
        onWardChanged('');
      });
    } else if (ward.trim().isNotEmpty && effectiveWard != ward) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onWardChanged(effectiveWard);
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LocationSearchField(
          key: const Key('customer_form_county'),
          label: 'County',
          value: effectiveCounty,
          items: counties,
          onChanged: (value) {
            onCountyChanged(value);
            final subs = units.subCountiesFor(value);
            if (subs.isNotEmpty) {
              onSubCountyChanged(subs.first);
              final w = units.wardsFor(value, subs.first);
              if (w.isNotEmpty) onWardChanged(w.first);
            } else {
              onSubCountyChanged('');
              onWardChanged('');
            }
          },
        ),
        const SizedBox(height: 12),
        LocationSearchField(
          key: const Key('customer_form_sub_county'),
          label: 'Sub-county',
          value: effectiveSub,
          items: subCounties,
          enabled: effectiveCounty.isNotEmpty,
          onChanged: (value) {
            onSubCountyChanged(value);
            final w = units.wardsFor(effectiveCounty, value);
            if (w.isNotEmpty) {
              onWardChanged(w.first);
            } else {
              onWardChanged('');
            }
          },
        ),
        const SizedBox(height: 12),
        LocationSearchField(
          key: const Key('customer_form_ward'),
          label: 'Ward',
          value: effectiveWard,
          items: wards,
          enabled: effectiveSub.isNotEmpty,
          onChanged: onWardChanged,
        ),
        const SizedBox(height: 4),
        Text(
          'Country: Kenya',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

