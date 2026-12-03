import 'customer_intelligence.dart';
import 'wallet_debt.dart';

double? _asDouble(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

List<String> _stringList(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item != null && item.toString().trim().isNotEmpty)
        item.toString().trim(),
  ];
}

class CustomerSummary {
  const CustomerSummary({
    required this.id,
    required this.name,
    this.customerCode,
    this.phone,
    this.email,
    this.city,
    this.county,
    this.subCounty,
    this.ward,
    this.latitude,
    this.longitude,
    this.locationValid,
    this.locationIssue = '',
    this.walletBalance,
    this.totalOutstanding,
    this.isActive = true,
    this.engagementTier = EngagementTier.prospect,
    this.buyerSegment = BuyerSegment.any,
    this.purchaseCount = 0,
    this.lifetimeSalesValue,
    this.lastPurchasedAt,
  });

  final int id;
  final String name;
  final String? customerCode;
  final String? phone;
  final String? email;
  final String? city;
  final String? county;
  final String? subCounty;
  final String? ward;
  /// Snapped map pin latitude (−90..90); null when never pinned.
  final double? latitude;
  /// Snapped map pin longitude (−180..180); null when never pinned.
  final double? longitude;
  /// When false, county/sub-county/ward is blank or not in the Kenya catalog.
  final bool? locationValid;
  final String locationIssue;
  final double? walletBalance;
  final double? totalOutstanding;
  final bool isActive;
  final EngagementTier engagementTier;
  final BuyerSegment buyerSegment;
  final int purchaseCount;
  final double? lifetimeSalesValue;
  final String? lastPurchasedAt;

  double get debtAmount => debtAmountFromWalletBalance(walletBalance);
  CustomerStanding get standing => standingFromWallet(walletBalance);

  bool get isBuyer => engagementTier == EngagementTier.buyer;

  bool get needsLocationFix => locationValid == false;

  /// True when both latitude and longitude are finite numbers.
  bool get hasLocationPing =>
      latitude != null &&
      longitude != null &&
      latitude!.isFinite &&
      longitude!.isFinite;

  String get locationLine {
    final parts = [
      ward,
      subCounty,
      county ?? city,
    ].map((p) => (p ?? '').trim()).where((p) => p.isNotEmpty);
    return parts.toSet().join(' · ');
  }

  /// `"lat, lng"` with 5 decimals when [hasLocationPing]; otherwise empty.
  String get locationPingLine {
    if (!hasLocationPing) return '';
    return '${latitude!.toStringAsFixed(5)}, ${longitude!.toStringAsFixed(5)}';
  }

  /// Directory subtitle: admin line and/or GPS coords (empty when both missing).
  String get locationDisplayLine {
    final parts = <String>[
      if (locationLine.isNotEmpty) locationLine,
      if (hasLocationPing) locationPingLine,
    ];
    return parts.join(' · ');
  }

  String get locationIssueLabel => switch (locationIssue) {
        'missing' => 'Missing location',
        'invalid_county' => 'Unknown county',
        'invalid_sub_county' => 'Sub-county mismatch',
        'invalid_ward' => 'Ward mismatch',
        _ => needsLocationFix ? 'Fix location' : '',
      };

  factory CustomerSummary.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final id = rawId is num
        ? rawId.toInt()
        : int.tryParse(rawId?.toString() ?? '');
    if (id == null) {
      throw FormatException('Customer response is missing id.');
    }
    return CustomerSummary(
      id: id,
      name: (json['name'] ?? '').toString(),
      customerCode: json['customer_code']?.toString(),
      phone: json['phone']?.toString(),
      email: json['email']?.toString(),
      city: json['city']?.toString(),
      county: json['county']?.toString(),
      subCounty: json['sub_county']?.toString(),
      ward: json['ward']?.toString(),
      latitude: _asDouble(json['latitude']),
      longitude: _asDouble(json['longitude']),
      locationValid: json.containsKey('location_valid')
          ? json['location_valid'] == true
          : null,
      locationIssue: (json['location_issue'] ?? '').toString(),
      walletBalance: _asDouble(json['wallet_balance']),
      totalOutstanding: _asDouble(json['total_outstanding']),
      isActive: json['is_active'] != false,
      engagementTier: EngagementTierX.fromApi(json['engagement_tier']?.toString()),
      buyerSegment: BuyerSegmentX.fromApi(json['buyer_segment']?.toString()),
      purchaseCount: (json['purchase_count'] as num?)?.toInt() ?? 0,
      lifetimeSalesValue: _asDouble(json['lifetime_sales_value']),
      lastPurchasedAt: json['last_purchased_at']?.toString(),
    );
  }
}

/// Server `location_status` query for customer directory filters.
enum CustomerLocationStatus {
  any,
  valid,
  invalid,
}

extension CustomerLocationStatusX on CustomerLocationStatus {
  String get apiValue => switch (this) {
        CustomerLocationStatus.any => '',
        CustomerLocationStatus.valid => 'valid',
        CustomerLocationStatus.invalid => 'invalid',
      };

  String get label => switch (this) {
        CustomerLocationStatus.any => 'Any location',
        CustomerLocationStatus.valid => 'Location OK',
        CustomerLocationStatus.invalid => 'Needs location fix',
      };
}

class CustomerStandingSummary {
  const CustomerStandingSummary({
    required this.standing,
    this.walletBalance,
    this.walletDebt = 0,
    this.walletCredit = 0,
    this.totalOutstanding = 0,
    this.lifetimeOrders = 0,
    this.lifetimeSalesTotal = 0,
    this.totalDebtIncurred = 0,
    this.totalDebtCollected = 0,
  });

  final CustomerStanding standing;
  final double? walletBalance;
  final double walletDebt;
  final double walletCredit;
  final double totalOutstanding;
  final int lifetimeOrders;
  final double lifetimeSalesTotal;
  final double totalDebtIncurred;
  final double totalDebtCollected;

  factory CustomerStandingSummary.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const CustomerStandingSummary(standing: CustomerStanding.good);
    }
    final standingRaw = (json['standing'] ?? '').toString().toLowerCase();
    final standing = switch (standingRaw) {
      'debt' => CustomerStanding.debt,
      'credit' => CustomerStanding.credit,
      _ => standingFromWallet(_asDouble(json['wallet_balance'])),
    };
    return CustomerStandingSummary(
      standing: standing,
      walletBalance: _asDouble(json['wallet_balance']),
      walletDebt: _asDouble(json['wallet_debt']) ?? 0,
      walletCredit: _asDouble(json['wallet_credit']) ?? 0,
      totalOutstanding: _asDouble(json['total_outstanding']) ?? 0,
      lifetimeOrders: (json['lifetime_orders'] as num?)?.toInt() ?? 0,
      lifetimeSalesTotal: _asDouble(json['lifetime_sales_total']) ?? 0,
      totalDebtIncurred: _asDouble(json['total_debt_incurred']) ?? 0,
      totalDebtCollected: _asDouble(json['total_debt_collected']) ?? 0,
    );
  }
}

class CustomerDetail {
  const CustomerDetail({
    required this.id,
    required this.name,
    this.customerCode,
    this.phone,
    this.email,
    this.address,
    this.city,
    this.county,
    this.subCounty,
    this.ward,
    this.notes,
    this.ownerName,
    this.gender,
    this.contactPerson,
    this.typicalGoods = const [],
    this.latitude,
    this.longitude,
    this.locationAccuracy,
    this.walletBalance,
    this.totalOutstanding,
    this.standing = CustomerStanding.good,
    this.standingSummary,
    this.recentOrders = const [],
    this.ledger = const [],
    this.isActive = true,
    this.engagementTier = EngagementTier.prospect,
    this.buyerSegment = BuyerSegment.any,
    this.purchaseCount = 0,
    this.lifetimeSalesValue,
    this.lastPurchasedAt,
    this.calls = const [],
    this.callsCount = 0,
    this.callsEnabled = true,
  });

  final int id;
  final String name;
  final String? customerCode;
  final String? phone;
  final String? email;
  final String? address;
  final String? city;
  final String? county;
  final String? subCounty;
  final String? ward;
  final String? notes;
  final String? ownerName;
  /// `male` / `female`, or null/empty for legacy records.
  final String? gender;
  final String? contactPerson;
  final List<String> typicalGoods;
  final double? latitude;
  final double? longitude;
  final double? locationAccuracy;
  final double? walletBalance;
  final double? totalOutstanding;
  final CustomerStanding standing;
  final CustomerStandingSummary? standingSummary;
  final List<CustomerOrderLite> recentOrders;
  final List<CustomerLedgerEntry> ledger;
  final bool isActive;
  final EngagementTier engagementTier;
  final BuyerSegment buyerSegment;
  final int purchaseCount;
  final double? lifetimeSalesValue;
  final String? lastPurchasedAt;
  final List<CustomerCallRecord> calls;
  final int callsCount;
  final bool callsEnabled;

  bool get isBuyer => engagementTier == EngagementTier.buyer;

  bool get hasLocationPing => latitude != null && longitude != null;

  double get debtAmount {
    final fromSummary = standingSummary?.walletDebt;
    if (fromSummary != null && fromSummary > 0) return fromSummary;
    return debtAmountFromWalletBalance(walletBalance);
  }

  double get creditAmount {
    final fromSummary = standingSummary?.walletCredit;
    if (fromSummary != null && fromSummary > 0) return fromSummary;
    final bal = walletBalance;
    if (bal == null || bal <= 0) return 0;
    return bal;
  }

  String get standingHeadline =>
      standingLabel(standing, debtAmount: debtAmount, credit: creditAmount);

  String get locationLine {
    final admin = [
      if (ward != null && ward!.trim().isNotEmpty) ward!.trim(),
      if (subCounty != null && subCounty!.trim().isNotEmpty) subCounty!.trim(),
      if (county != null && county!.trim().isNotEmpty) county!.trim(),
    ].join(', ');
    final parts = [
      if (address != null && address!.trim().isNotEmpty) address!.trim(),
      if (admin.isNotEmpty) admin else if (city != null && city!.trim().isNotEmpty)
        city!.trim(),
    ];
    return parts.join(' · ');
  }

  factory CustomerDetail.fromDetailJson(Map<String, dynamic> json) {
    final customer = Map<String, dynamic>.from(
      json['customer'] is Map
          ? Map<String, dynamic>.from(json['customer'] as Map)
          : json,
    );
    final summaryMap = json['standing_summary'] is Map
        ? Map<String, dynamic>.from(json['standing_summary'] as Map)
        : null;
    final summary = CustomerStandingSummary.fromJson(summaryMap);
    final standingRaw =
        (summaryMap?['standing'] ?? customer['standing'])
            ?.toString()
            .toLowerCase() ??
        '';
    final standing = switch (standingRaw) {
      'debt' => CustomerStanding.debt,
      'credit' => CustomerStanding.credit,
      _ => standingFromWallet(_asDouble(customer['wallet_balance'])),
    };

    final orders = <CustomerOrderLite>[];
    final rawOrders = json['orders'];
    if (rawOrders is List) {
      for (final item in rawOrders) {
        if (item is Map) {
          orders.add(
            CustomerOrderLite.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    final ledger = <CustomerLedgerEntry>[];
    final rawLedger = json['ledger'];
    if (rawLedger is List) {
      for (final item in rawLedger) {
        if (item is Map) {
          ledger.add(
            CustomerLedgerEntry.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    return CustomerDetail(
      id: (customer['id'] as num).toInt(),
      name: (customer['name'] ?? '').toString(),
      customerCode: customer['customer_code']?.toString(),
      phone: customer['phone']?.toString(),
      email: customer['email']?.toString(),
      address: customer['address']?.toString(),
      city: customer['city']?.toString(),
      county: customer['county']?.toString(),
      subCounty: customer['sub_county']?.toString(),
      ward: customer['ward']?.toString(),
      notes: customer['notes']?.toString(),
      ownerName: customer['owner_name']?.toString(),
      gender: () {
        final raw = customer['gender']?.toString().trim().toLowerCase() ?? '';
        return raw.isEmpty ? null : raw;
      }(),
      contactPerson: customer['contact_person']?.toString(),
      typicalGoods: _stringList(customer['typical_goods']),
      latitude: _asDouble(customer['latitude']),
      longitude: _asDouble(customer['longitude']),
      locationAccuracy: _asDouble(customer['location_accuracy']),
      walletBalance: _asDouble(customer['wallet_balance']),
      totalOutstanding: _asDouble(customer['total_outstanding']),
      standing: standing,
      standingSummary: summary,
      recentOrders: orders,
      ledger: ledger,
      isActive: customer['is_active'] != false,
      engagementTier: EngagementTierX.fromApi(
        customer['engagement_tier']?.toString(),
      ),
      buyerSegment: BuyerSegmentX.fromApi(
        customer['buyer_segment']?.toString(),
      ),
      purchaseCount: (customer['purchase_count'] as num?)?.toInt() ?? 0,
      lifetimeSalesValue: _asDouble(customer['lifetime_sales_value']),
      lastPurchasedAt: customer['last_purchased_at']?.toString(),
      calls: _callRecords(json['calls']),
      callsCount: (json['calls_count'] as num?)?.toInt() ?? 0,
      callsEnabled: json['calls_enabled'] != false,
    );
  }
}

/// One recorded call on the customer detail screen.
///
/// The row has a date, outcome, staff name, and note. It does not carry a
/// phone number.
class CustomerCallRecord {
  const CustomerCallRecord({
    required this.id,
    required this.calledOn,
    required this.outcomeLabel,
    required this.calledBy,
    required this.summary,
  });

  final int id;
  final String calledOn;
  final String outcomeLabel;
  final String calledBy;
  final String summary;

  factory CustomerCallRecord.fromJson(Map<String, dynamic> json) {
    return CustomerCallRecord(
      id: (json['id'] as num?)?.toInt() ?? 0,
      calledOn: (json['called_on'] ?? '').toString(),
      outcomeLabel: (json['outcome_label'] ?? 'Called').toString(),
      calledBy: (json['called_by'] ?? '').toString(),
      summary: (json['request_summary'] ?? '').toString(),
    );
  }
}

List<CustomerCallRecord> _callRecords(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map)
        CustomerCallRecord.fromJson(Map<String, dynamic>.from(item)),
  ];
}

class CustomerOrderLite {
  const CustomerOrderLite({
    required this.id,
    required this.saleNumber,
    required this.total,
    this.createdAt,
    this.debtAmount = 0,
    this.paidAmount = 0,
    this.paymentStatus = 'paid',
    this.notes,
    this.itemCount,
    this.clientChannel,
  });

  final int id;
  final String saleNumber;
  final double total;
  final String? createdAt;
  final double debtAmount;
  final double paidAmount;
  final String paymentStatus;
  final String? notes;
  final int? itemCount;
  final String? clientChannel;

  bool get hasOpenDebt => debtAmount > 0.009;

  factory CustomerOrderLite.fromJson(Map<String, dynamic> json) {
    return CustomerOrderLite(
      id: (json['id'] as num?)?.toInt() ?? 0,
      saleNumber: (json['sale_number'] ?? json['id'] ?? '').toString(),
      total: _asDouble(json['total']) ?? 0,
      createdAt:
          json['occurred_at']?.toString() ??
          json['created_at']?.toString() ??
          json['sale_date']?.toString(),
      debtAmount: _asDouble(json['debt_amount']) ?? 0,
      paidAmount:
          _asDouble(json['paid_amount']) ?? _asDouble(json['amount_paid']) ?? 0,
      paymentStatus: (json['payment_status'] ?? 'paid').toString(),
      notes: json['notes']?.toString(),
      itemCount: (json['item_count'] as num?)?.toInt(),
      clientChannel: json['client_channel']?.toString(),
    );
  }
}

class CustomerLedgerEntry {
  const CustomerLedgerEntry({
    required this.id,
    required this.transactionType,
    required this.sourceType,
    required this.amount,
    this.reference = '',
    this.notes = '',
    this.saleId,
    this.saleNumber,
    this.createdAt,
    this.occurredAt,
    this.previousDebt,
    this.newDebt,
    this.paymentAmount,
    this.debtAdded,
    this.balanceAfter,
    this.receiptImageUrl = '',
    this.paymentMethod = '',
    this.paymentMethodLabel = '',
    this.payerName = '',
    this.payerPhone = '',
    this.mpesaDestination = '',
    this.mpesaDestinationLabel = '',
    this.receivedBy = '',
  });

  final int id;
  final String transactionType;
  final String sourceType;
  final double amount;
  final String reference;
  final String notes;
  final int? saleId;
  final String? saleNumber;
  final String? createdAt;
  final String? occurredAt;
  final double? previousDebt;
  final double? newDebt;
  final double? paymentAmount;
  final double? debtAdded;
  final double? balanceAfter;

  /// Payment screenshot URL for debt settlements (empty when none).
  final String receiptImageUrl;
  final String paymentMethod;
  final String paymentMethodLabel;
  final String payerName;
  final String payerPhone;
  final String mpesaDestination;
  final String mpesaDestinationLabel;
  final String receivedBy;

  bool get isSettlement =>
      sourceType == 'debt_settlement' ||
      (transactionType == 'credit' && sourceType != 'debt');

  bool get stillOwes {
    if (newDebt != null) return newDebt! > 0.005;
    if (balanceAfter != null) return balanceAfter! < -0.005;
    return false;
  }

  double get remainingDebt {
    if (newDebt != null && newDebt! > 0.005) return newDebt!;
    if (balanceAfter != null && balanceAfter! < -0.005) {
      return -balanceAfter!;
    }
    return 0;
  }

  factory CustomerLedgerEntry.fromJson(Map<String, dynamic> json) {
    return CustomerLedgerEntry(
      id: (json['id'] as num?)?.toInt() ?? 0,
      transactionType: (json['transaction_type'] ?? '').toString(),
      sourceType: (json['source_type'] ?? '').toString(),
      amount: _asDouble(json['amount']) ?? 0,
      reference: (json['reference'] ?? '').toString(),
      notes: (json['notes'] ?? '').toString(),
      saleId: (json['sale'] as num?)?.toInt(),
      saleNumber: json['sale_number']?.toString(),
      createdAt: json['created_at']?.toString(),
      occurredAt: json['occurred_at']?.toString(),
      previousDebt: _asDouble(json['previous_debt']),
      newDebt: _asDouble(json['new_debt']),
      paymentAmount: _asDouble(json['payment_amount']),
      debtAdded: _asDouble(json['debt_added']),
      balanceAfter: _asDouble(json['balance_after']),
      receiptImageUrl: (json['receipt_image_url'] ?? '').toString(),
      paymentMethod: (json['payment_method'] ?? '').toString(),
      paymentMethodLabel: (json['payment_method_label'] ?? '').toString(),
      payerName: (json['payer_name'] ?? '').toString(),
      payerPhone: (json['payer_phone'] ?? '').toString(),
      mpesaDestination: (json['mpesa_destination'] ?? '').toString(),
      mpesaDestinationLabel:
          (json['mpesa_destination_label'] ?? '').toString(),
      receivedBy: (json['received_by'] ?? json['created_by_name'] ?? '')
          .toString(),
    );
  }
}

class DebtAgingBuckets {
  const DebtAgingBuckets({
    this.current = 0,
    this.pending = 0,
    this.overdue = 0,
  });

  final double current;
  final double pending;
  final double overdue;

  double get total => current + pending + overdue;

  /// Buckets open debt on recent orders by age of [CustomerOrderLite.createdAt].
  static DebtAgingBuckets fromOrders(
    List<CustomerOrderLite> orders, {
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    var current = 0.0;
    var pending = 0.0;
    var overdue = 0.0;
    for (final order in orders) {
      if (!order.hasOpenDebt) continue;
      final when = DateTime.tryParse(order.createdAt ?? '');
      final days = when == null ? 0 : clock.difference(when).inDays;
      if (days <= 14) {
        current += order.debtAmount;
      } else if (days <= 30) {
        pending += order.debtAmount;
      } else {
        overdue += order.debtAmount;
      }
    }
    return DebtAgingBuckets(
      current: current,
      pending: pending,
      overdue: overdue,
    );
  }
}

class CustomerDraft {
  const CustomerDraft({
    required this.name,
    this.phone = '',
    this.email = '',
    this.notes = '',
    this.ownerName = '',
    this.gender = '',
    this.contactPerson = '',
    this.city = '',
    this.county = '',
    this.subCounty = '',
    this.ward = '',
    this.address = '',
    this.typicalGoods = const [],
    this.latitude,
    this.longitude,
    this.locationAccuracy,
  });

  final String name;
  final String phone;
  final String email;
  final String notes;
  final String ownerName;
  final String gender;
  final String contactPerson;
  final String city;
  final String county;
  final String subCounty;
  final String ward;
  final String address;
  final List<String> typicalGoods;
  final double? latitude;
  final double? longitude;
  final double? locationAccuracy;

  bool get hasLocationPing => latitude != null && longitude != null;

  /// Same draft without GPS — used to retry save when site-pin sync fails.
  CustomerDraft withoutLocationPing() {
    return CustomerDraft(
      name: name,
      phone: phone,
      email: email,
      notes: notes,
      ownerName: ownerName,
      gender: gender,
      contactPerson: contactPerson,
      city: city,
      county: county,
      subCounty: subCounty,
      ward: ward,
      address: address,
      typicalGoods: typicalGoods,
    );
  }

  Map<String, dynamic> toJson() {
    final genderValue = gender.trim().toLowerCase();
    final lat = (latitude != null && latitude!.isFinite) ? latitude : null;
    final lng = (longitude != null && longitude!.isFinite) ? longitude : null;
    final accuracy =
        (locationAccuracy != null && locationAccuracy!.isFinite)
            ? locationAccuracy
            : null;
    return {
      'name': name.trim(),
      'phone': phone.trim(),
      if (email.trim().isNotEmpty) 'email': email.trim(),
      if (notes.trim().isNotEmpty) 'notes': notes.trim(),
      'owner_name': ownerName.trim(),
      if (genderValue == 'male' || genderValue == 'female')
        'gender': genderValue,
      'contact_person': contactPerson.trim(),
      'city': (county.trim().isNotEmpty ? county : city).trim(),
      'county': county.trim(),
      'sub_county': subCounty.trim(),
      'ward': ward.trim(),
      'address': address.trim(),
      'typical_goods': [
        for (final item in typicalGoods)
          if (item.trim().isNotEmpty) item.trim(),
      ],
      if (lat != null) 'latitude': lat,
      if (lng != null) 'longitude': lng,
      if (accuracy != null) 'location_accuracy': accuracy,
    };
  }
}

class CustomersModuleSettings {
  const CustomersModuleSettings({
    this.showWalletBalance = true,
    this.enableWalletPayment = true,
    this.enableCustomerCreate = true,
    this.enableCustomerEdit = true,
    this.allowQuickAddAtPos = true,
  });

  final bool showWalletBalance;
  final bool enableWalletPayment;
  final bool enableCustomerCreate;
  final bool enableCustomerEdit;
  final bool allowQuickAddAtPos;

  factory CustomersModuleSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const CustomersModuleSettings();

    // Supports flat flags or GET /api/settings/customers/ shape:
    // { "module": "customers", "settings": { "key": { "value": true } } }
    var values = Map<String, dynamic>.from(json);
    final nested = json['settings'];
    if (nested is Map) {
      final flat = <String, dynamic>{};
      for (final entry in nested.entries) {
        final raw = entry.value;
        if (raw is Map && raw.containsKey('value')) {
          flat[entry.key.toString()] = raw['value'];
        } else {
          flat[entry.key.toString()] = raw;
        }
      }
      values = flat;
    }

    bool read(String key, bool fallback) {
      if (!values.containsKey(key)) return fallback;
      return values[key] == true;
    }

    return CustomersModuleSettings(
      showWalletBalance: read('show_wallet_balance', true),
      enableWalletPayment: read('enable_wallet_payment', true),
      enableCustomerCreate: read('enable_customer_create', true),
      enableCustomerEdit: read('enable_customer_edit', true),
      allowQuickAddAtPos: read('allow_quick_add_at_pos', true),
    );
  }

  bool canSettleDebt({required bool hasUpdatePermission}) =>
      hasUpdatePermission && showWalletBalance && enableWalletPayment;
}
