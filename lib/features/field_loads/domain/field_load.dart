/// Stock a field agent is carrying, and the sales already recorded on it.
///
/// Quantities are whole numbers. Taken and sold are 0–100000. Returned and
/// missing are null until the agent submits a count. Money strings are the
/// API's 2-decimal amounts. This model does not move stock.
class FieldLoadBook {
  const FieldLoadBook({
    required this.canIssue,
    required this.canApprove,
    required this.loads,
  });

  final bool canIssue;
  final bool canApprove;

  /// Newest first, at most 100, matching the API cap.
  final List<FieldLoad> loads;

  factory FieldLoadBook.fromJson(Map<String, dynamic> json) {
    final raw = json['results'];
    final loads = <FieldLoad>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          loads.add(FieldLoad.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return FieldLoadBook(
      canIssue: json['can_issue'] == true,
      canApprove: json['can_approve'] == true,
      loads: loads,
    );
  }
}

/// One issued load. [status] is `open`, `pending_review`, or `accepted`.
class FieldLoad {
  const FieldLoad({
    required this.id,
    required this.status,
    required this.agentName,
    required this.lines,
    required this.expected,
    required this.collected,
    this.reference = '',
    this.displayStatus = '',
    this.unitsTaken = 0,
    this.unitsSold = 0,
    this.issuedAt = '',
    this.reviewNote = '',
    this.sales = const [],
    this.cash = '0.00',
    this.mpesa = '0.00',
    this.credit = '0.00',
  });

  final int id;
  final String status;
  final String agentName;
  final List<FieldLoadLine> lines;
  final String reference;
  final String displayStatus;
  final int unitsTaken;
  final int unitsSold;

  /// ISO timestamp from the server. Empty when the load has no issue time.
  final String issuedAt;

  /// Manager note when the written load or return count was sent back.
  final String reviewNote;

  /// Completed sales on this load, newest first from the API, 0–500.
  final List<FieldLoadSale> sales;

  /// Sale totals on this load, as a decimal string. Empty becomes `0.00`.
  final String expected;
  final String collected;
  final String cash;
  final String mpesa;
  final String credit;

  bool get isOpen => status == 'open';
  bool get isPending => status == 'pending_review';
  bool get isAwaitingIssue => status == 'awaiting_issue';
  bool get isIssueRejected => status == 'issue_rejected';

  factory FieldLoad.fromJson(Map<String, dynamic> json) {
    final rawLines = json['lines'];
    final lines = <FieldLoadLine>[];
    if (rawLines is List) {
      for (final item in rawLines) {
        if (item is Map) {
          lines.add(FieldLoadLine.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final rawSales = json['sales'];
    final sales = <FieldLoadSale>[];
    if (rawSales is List) {
      for (final item in rawSales) {
        if (item is Map) {
          sales.add(FieldLoadSale.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final money = json['money'];
    final moneyMap = money is Map ? Map<String, dynamic>.from(money) : const {};
    return FieldLoad(
      id: int.tryParse('${json['id']}') ?? 0,
      status: (json['status'] ?? '').toString(),
      agentName: (json['agent_name'] ?? '').toString(),
      lines: lines,
      expected: (moneyMap['expected'] ?? '0.00').toString(),
      collected: (moneyMap['collected'] ?? '0.00').toString(),
      cash: (moneyMap['cash'] ?? '0.00').toString(),
      mpesa: (moneyMap['mpesa'] ?? '0.00').toString(),
      credit: (moneyMap['credit'] ?? '0.00').toString(),
      reference: (json['reference'] ?? '').toString(),
      displayStatus: (json['display_status'] ?? '').toString(),
      unitsTaken: int.tryParse('${json['units_taken'] ?? 0}') ?? 0,
      unitsSold: int.tryParse('${json['units_sold'] ?? 0}') ?? 0,
      issuedAt: (json['issued_at'] ?? '').toString(),
      reviewNote: (json['review_note'] ?? '').toString(),
      sales: sales,
    );
  }
}

/// One sale recorded against a field load (completed or waiting approval).
class FieldLoadSale {
  const FieldLoadSale({
    required this.id,
    required this.saleNumber,
    required this.total,
    required this.amountPaid,
    required this.paymentMethod,
    this.customerName = '',
    this.status = 'completed',
  });

  final int id;
  final String saleNumber;
  final String total;
  final String amountPaid;
  final String paymentMethod;
  final String customerName;

  /// ``completed`` or ``pending_approval``. Empty becomes ``completed``.
  final String status;

  bool get isAwaitingApproval => status == 'pending_approval';

  factory FieldLoadSale.fromJson(Map<String, dynamic> json) {
    final rawStatus = (json['status'] ?? 'completed').toString();
    return FieldLoadSale(
      id: int.tryParse('${json['id']}') ?? 0,
      saleNumber: (json['sale_number'] ?? '').toString(),
      total: (json['total'] ?? '0.00').toString(),
      amountPaid: (json['amount_paid'] ?? '0.00').toString(),
      paymentMethod: (json['payment_method'] ?? '').toString(),
      customerName: (json['customer_name'] ?? '').toString(),
      status: rawStatus.isEmpty ? 'completed' : rawStatus,
    );
  }
}

/// Whether this load has recorded any sales yet.
///
/// Prefers [FieldLoad.sales], then [FieldLoad.unitsSold], then line sold qty.
bool fieldLoadHasSales(FieldLoad? load) {
  if (load == null) return false;
  if (load.sales.isNotEmpty) return true;
  if (load.unitsSold > 0) return true;
  return load.lines.any((line) => line.sold > 0);
}

/// Empty-state sentence when a load has no sales.
///
/// Returns empty when there are sales. Open loads say "yet"; closed loads do not.
String fieldLoadNoSalesLabel(FieldLoad? load) {
  if (fieldLoadHasSales(load)) return '';
  if (load?.isOpen == true) return 'No sales yet on this load.';
  return 'No sales on this load.';
}

/// Whether [paymentMethod] is a debt / on-account tender.
bool fieldLoadPaymentIsDebt(String paymentMethod) {
  final method = paymentMethod.trim().toLowerCase();
  return method == 'debt' || method == 'credit' || method == 'on_account';
}

/// One product on a load.
class FieldLoadLine {
  const FieldLoadLine({
    required this.id,
    required this.productId,
    this.variantId,
    required this.productName,
    required this.taken,
    required this.sold,
    required this.returned,
    required this.missing,
    required this.stillOut,
    this.unitPrice = '0.00',
    this.wholesalePrice = '0.00',
    this.retailPrice = '0.00',
    this.available = 0,
  });

  final int id;
  final int productId;
  final int? variantId;
  final String productName;

  /// Units that left the shop. 1–100000.
  final int taken;

  /// Units already sold from this load. 0–[taken].
  final int sold;

  /// Null until a return count is submitted. Then 0 through unsold.
  final int? returned;
  final int? missing;

  /// Taken minus sold minus any returned units.
  final int stillOut;

  /// Default Retail (MRP) charge as a decimal string.
  final String unitPrice;

  /// Wholesale (selling) floor as a decimal string.
  final String wholesalePrice;

  /// Retail (MRP) preset as a decimal string.
  final String retailPrice;

  /// Units still available to sell: taken minus sold.
  final int available;

  factory FieldLoadLine.fromJson(Map<String, dynamic> json) {
    int whole(Object? value) => int.tryParse('${value ?? 0}') ?? 0;
    int? optional(Object? value) {
      if (value == null || value == '') return null;
      return int.tryParse('$value');
    }

    final unit = (json['unit_price'] ?? '0.00').toString();
    final retail = (json['retail_price'] ?? unit).toString();
    final wholesale = (json['wholesale_price'] ?? unit).toString();

    return FieldLoadLine(
      id: whole(json['id']),
      productId: whole(json['product_id']),
      variantId: json['variant_id'] == null ? null : whole(json['variant_id']),
      productName: (json['product_name'] ?? '').toString(),
      taken: whole(json['quantity_taken']),
      sold: whole(json['quantity_sold']),
      returned: optional(json['quantity_returned']),
      missing: optional(json['quantity_missing']),
      stillOut: whole(json['still_out']),
      unitPrice: unit,
      wholesalePrice: wholesale,
      retailPrice: retail,
      available: whole(json['available'] ?? (whole(json['quantity_taken']) - whole(json['quantity_sold']))),
    );
  }
}

/// Body for one product already on the load.
///
/// [quantity] must be a whole number from 1 to the unsold remainder.
/// [amountPaid] is a decimal string, 0 through the sale total. [customerId]
/// is required when the sale is not fully paid. [paymentMethod] is `cash`,
/// `mpesa`, or `debt` (`credit` / `on_account` aliases still work). Returns
/// a map the API accepts. Does not change shop stock, and does not create a
/// field order. A sale of several products uses [fieldLoadSellLinesBody].
Map<String, dynamic> fieldLoadSellBody({
  required int productId,
  int? variantId,
  required int quantity,
  int? customerId,
  required String amountPaid,
  String paymentMethod = 'cash',
  String clientChannel = 'mobile',
}) {
  final method = fieldLoadPaymentIsDebt(paymentMethod) ? 'debt' : paymentMethod;
  return {
    'product_id': productId,
    'variant_id': ?variantId,
    'quantity': quantity,
    'customer_id': customerId,
    'amount_paid': fieldLoadPaymentIsDebt(method) ? '0' : amountPaid,
    'payment_method': method,
    'client_channel': clientChannel,
  };
}

/// Body for one sale that takes several products already on the load.
///
/// [lines] holds 1–40 maps, each with `product_id`, `quantity` from 1 to
/// the unsold remainder, optional `unit_price` (catalog selling price or
/// higher), and `variant_id` when the load line has one.
/// [amountPaid] covers the whole sale. [customerId] is required when the
/// sale is not fully paid or the method is debt. Does not change shop stock.
Map<String, dynamic> fieldLoadSellLinesBody({
  required List<Map<String, dynamic>> lines,
  int? customerId,
  required String amountPaid,
  String paymentMethod = 'cash',
  String clientChannel = 'mobile',
}) {
  final method = fieldLoadPaymentIsDebt(paymentMethod) ? 'debt' : paymentMethod;
  return {
    'lines': lines.take(40).toList(),
    'customer_id': customerId,
    'amount_paid': fieldLoadPaymentIsDebt(method) ? '0' : amountPaid,
    'payment_method': method,
    'client_channel': clientChannel,
  };
}

/// Missing units once the shop has counted what came back.
///
/// Returns null when [returned] is null. Otherwise `taken - sold - returned`.
int? fieldLoadMissing({required int taken, required int sold, int? returned}) {
  if (returned == null) return null;
  return taken - sold - returned;
}

/// Body to create or revise a field load.
///
/// [agentId] is the carrier login id (own id for Field Sales). [lines] holds
/// 1–40 maps with `product_id`, whole `quantity` from 1 to 100000, and
/// optional `variant_id` when the product has sizes/colours.
Map<String, dynamic> fieldLoadIssueBody({
  required int agentId,
  required List<Map<String, dynamic>> lines,
}) {
  return {
    'agent_id': agentId,
    'lines': lines.take(40).toList(),
  };
}
