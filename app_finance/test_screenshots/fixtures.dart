// Dữ liệu mẫu cho ảnh chụp giao diện.
final family = <String, dynamic>{
  'id': 1,
  'name': 'Nhà Minh An',
  'role': 'owner',
  'month_start_day': 1,
  'me': 1,
  'members': [
    {'id': 1, 'name': 'Minh An', 'email': 'an@example.com'},
    {'id': 2, 'name': 'Thu Lan', 'email': 'lan@example.com'},
  ],
};

Map<String, dynamic> _cat(int id, String name, String type) => {
  'id': id,
  'name': name,
  'type': type,
  'is_hidden': false,
};

final categories = [
  for (final (i, n) in [
    'Ăn uống',
    'Điện',
    'Nước',
    'Internet',
    'Học phí',
    'Nhà cửa',
    'Xăng xe',
    'Bảo hiểm',
    'Y tế',
    'Giải trí',
    'Mua sắm',
    'Phí & lãi tài chính',
    'Khác',
  ].indexed)
    _cat(i + 1, n, 'expense'),
  for (final (i, n) in ['Lương chính', 'Lương phụ/Freelance', 'Kinh doanh', 'Lãi tiền gửi/Đầu tư', 'Thu khác'].indexed)
    _cat(i + 50, n, 'income'),
];

final accounts = [
  {
    'id': 1,
    'name': 'Tiền mặt',
    'type': 'cash',
    'status': 'active',
    'current_balance': '3250000.00',
    'opening_balance': '0',
  },
  {
    'id': 2,
    'name': 'Vietcombank',
    'type': 'bank',
    'status': 'active',
    'current_balance': '48620000.00',
    'opening_balance': '0',
  },
  {
    'id': 3,
    'name': 'MoMo',
    'type': 'ewallet',
    'status': 'active',
    'current_balance': '850000.00',
    'opening_balance': '0',
  },
];

final cards = [
  {
    'id': 1,
    'card_name': 'Visa Platinum',
    'bank_name': 'ACB',
    'network': 'visa',
    'last_four_digits': '4821',
    'credit_limit': '80000000.00',
    'current_debt': 12450000,
    'available_limit': 67550000,
    'status': 'active',
    'next_statement_date': '2026-12-20',
    'unbilled_amount': 3450000,
    'latest_statement': {
      'statement_date': '2026-11-20',
      'due_date': '2026-12-05',
      'statement_amount': '9000000.00',
      'remaining_amount': '9000000.00',
    },
  },
  {
    'id': 2,
    'card_name': 'World Mastercard',
    'bank_name': 'Techcombank',
    'network': 'mastercard',
    'last_four_digits': '1290',
    'credit_limit': '50000000.00',
    'current_debt': 2300000,
    'available_limit': 47700000,
    'status': 'active',
    'next_statement_date': '2026-12-25',
    'unbilled_amount': 2300000,
    'latest_statement': null,
  },
];

final loans = [
  {
    'id': 1,
    'name': 'Vay mua nhà',
    'lender': 'BIDV',
    'status': 'active',
    'original_principal': '1200000000.00',
    'tracking_principal': '1200000000.00',
    'outstanding_principal': 1020000000,
    'annual_interest_rate': '9.0000',
    'current_rate': 8.5,
    'projected_end_date': '2036-12-16',
    'next_due': {'due_date': '2026-12-16', 'remaining_due': 17650000},
  },
  {
    'id': 2,
    'name': 'Vay mua xe',
    'lender': 'VPBank',
    'status': 'active',
    'original_principal': '400000000.00',
    'tracking_principal': '400000000.00',
    'outstanding_principal': 150000000,
    'annual_interest_rate': '10.5000',
    'current_rate': 10.5,
    'projected_end_date': '2028-06-10',
    'next_due': {'due_date': '2027-01-10', 'remaining_due': 9800000},
  },
];

Map<String, dynamic> _tx(
  int id,
  String date,
  String kind,
  int amount,
  int? catId,
  String? desc, {
  String method = 'bank',
  int acc = 2,
  String status = 'confirmed',
  String nature = 'consumption',
  bool paid = true,
}) {
  final cat = catId == null ? null : categories.firstWhere((c) => c['id'] == catId);
  return {
    'id': id,
    'transaction_date': date,
    'kind': kind,
    'amount': '$amount.00',
    'description': desc,
    'status': status,
    'payment_method': method,
    'expense_nature': kind == 'expense' ? nature : null,
    'category': cat,
    'account': method == 'credit_card' ? null : accounts.firstWhere((a) => a['id'] == acc),
    'to_account': kind == 'transfer' ? accounts[0] : null,
    'credit_card': method == 'credit_card' ? cards[0] : null,
    'paid_at': kind == 'expense' && status == 'confirmed' && paid ? '$date 10:00:00' : null,
    'paid_deduct_account': paid,
    'performer': {'id': id.isEven ? 2 : 1, 'name': id.isEven ? 'Thu Lan' : 'Minh An'},
  };
}

final transactions = {
  'data': [
    _tx(1, '2026-12-02', 'expense', 185000, 1, 'Phở sáng cả nhà', method: 'cash', acc: 1, paid: false),
    _tx(2, '2026-12-02', 'expense', 2350000, 11, 'Siêu thị Co.op', method: 'credit_card'),
    {
      ..._tx(10, '2026-12-02', 'expense', 1800000, 7, 'Vé xe khách'),
      'group': {'id': 1, 'name': 'Đi về Tết'},
      'expense_group_id': 1,
    },
    {
      ..._tx(11, '2026-12-01', 'expense', 4200000, 11, 'Quà biếu ông bà'),
      'group': {'id': 1, 'name': 'Đi về Tết'},
      'expense_group_id': 1,
    },
    {
      ..._tx(12, '2026-12-01', 'expense', 950000, 1, 'Ăn dọc đường'),
      'group': {'id': 1, 'name': 'Đi về Tết'},
      'expense_group_id': 1,
    },
    _tx(3, '2026-12-02', 'expense', 520000, 7, null, method: 'ewallet', acc: 3, status: 'draft'),
    _tx(4, '2026-12-01', 'income', 32000000, 50, 'Lương tháng 11'),
    _tx(5, '2026-12-01', 'transfer', 3000000, null, null),
    _tx(6, '2026-12-01', 'expense', 1250000, 2, 'Tiền điện T11'),
    _tx(7, '2026-11-30', 'expense', 6500000, 5, 'Học phí bé Na'),
    _tx(8, '2026-11-30', 'expense', 350000, 12, 'Phí thường niên thẻ', method: 'credit_card', nature: 'financial'),
    _tx(9, '2026-11-29', 'income', 4500000, 51, 'Dự án freelance'),
  ],
};

Map<String, dynamic> _line(int catId, int planned, int actual, [String? note, int recurring = 0, int? paid]) {
  final c = categories.firstWhere((c) => c['id'] == catId);
  return {
    'pending_amount': paid ?? 0,
    'outstanding': planned > actual ? planned - actual : 0,
    'category_id': catId,
    'category_name': c['name'],
    'planned_amount': planned,
    'actual_amount': actual,
    'difference': actual - planned,
    'note': note,
    'recurring_amount': recurring,
    'extra_planned': planned - recurring,
  };
}

final expenseBudgets = [
  _line(1, 6000000, 4850000, null, 0, 185000),
  _line(2, 1500000, 1250000),
  _line(4, 300000, 300000, null, 300000),
  _line(5, 6500000, 6500000, null, 6500000),
  _line(7, 1200000, 1450000),
  _line(11, 3000000, 4350000, 'Mua sắm Tết'),
  _line(9, 1000000, 0),
  _line(13, 500000, 120000),
];
final incomeBudgets = [_line(50, 32000000, 32000000), _line(51, 5000000, 4500000), _line(53, 200000, 0)];

final dashboard = {
  'period': {'year': 2026, 'month': 12, 'start': '2026-12-01', 'end': '2026-12-31'},
  'income': {
    'planned': 37200000,
    'actual': 36500000,
    'difference': -700000,
    'scope': 'Tổng giao dịch thu đã xác nhận trong tháng',
  },
  'expense': {
    'planned': 20000000,
    'actual': 18820000,
    'difference': -1180000,
    'pending': 185000,
    'consumption': 16470000,
    'financial': 2350000,
    'scope': 'Chi tiêu theo ngày giao dịch (gồm mua bằng thẻ), không gồm trả nợ gốc và thanh toán thẻ',
  },
  'remaining': {
    'planned': 15000000,
    'actual': 12500000,
    'difference': -2500000,
    'scope': 'Do người dùng tự nhập',
    'reference_income_minus_expense': 17680000,
  },
  'cash_flow': {
    'inflow': 36500000,
    'outflow': 29400000,
    'net': 7100000,
    'by_type': {},
    'scope': 'Tiền thực vào/ra tài khoản',
  },
  'net_worth': {
    'cash_accounts': 52720000,
    'assets': 685000000,
    'total_assets': 737720000,
    'card_debt': 14750000,
    'loan_debt': 1170000000,
    'total_debt': 1184750000,
    'net_worth': -447030000,
  },
  'due_soon': {
    'total': 26650000,
    'items': [
      {
        'type': 'credit_card',
        'id': 1,
        'parent_id': 1,
        'name': 'Visa Platinum',
        'due_date': '2026-12-05',
        'amount': 9000000,
        'overdue': false,
      },
      {
        'type': 'loan',
        'id': 1,
        'parent_id': 1,
        'name': 'Vay mua nhà',
        'due_date': '2026-12-16',
        'amount': 17650000,
        'overdue': false,
      },
    ],
  },
  'accumulation': {
    'planned': 5000000,
    'actual': 6000000,
    'difference': 1000000,
    'planned_input': 5000000,
    'actual_input': 6000000,
    'assets_total': 685000000,
    'scope': 'Do người dùng tự nhập theo tháng',
  },
  'expense_lines': expenseBudgets,
  'unpaid_expenses': [_tx(1, '2026-12-02', 'expense', 185000, 1, 'Phở sáng cả nhà', method: 'cash', acc: 1, paid: false)],
  'recurring': recurring,
  'expense_groups': [
    {
      'id': 1,
      'name': 'Đi về Tết',
      'planned_amount': 8000000,
      'total': 6950000,
      'items': [
        {'id': 1, 'name': 'Vé xe', 'transaction_date': '2026-12-20', 'amount': 1800000, 'performer': {'id': 1, 'name': 'Minh An'}},
        {'id': 2, 'name': 'Quà biếu', 'transaction_date': '2026-12-22', 'amount': 4200000, 'performer': {'id': 2, 'name': 'Thu Lan'}},
        {'id': 3, 'name': 'Ăn uống', 'transaction_date': '2026-12-24', 'amount': 950000, 'performer': null},
      ],
    },
  ],
  'by_member': {
    'items': [
      {
        'id': 1, 'name': 'Minh An', 'income': 32000000, 'expense': 9800000, 'net': 22200000,
        'pending': 1500000, 'pending_count': 1, 'count': 14, 'expense_share': 52.1, 'income_share': 87.7,
        'top_expense': [
          {'name': 'Ăn uống', 'amount': 4200000, 'count': 8},
          {'name': 'Xăng xe', 'amount': 1800000, 'count': 3},
          {'name': 'Internet', 'amount': 300000, 'count': 1},
        ],
        'top_income': [{'name': 'Lương', 'amount': 32000000, 'count': 1}],
      },
      {
        'id': 2, 'name': 'Thu Lan', 'income': 4500000, 'expense': 7400000, 'net': -2900000,
        'pending': 0, 'pending_count': 0, 'count': 9, 'expense_share': 39.3, 'income_share': 12.3,
        'top_expense': [
          {'name': 'Học phí', 'amount': 6500000, 'count': 1},
          {'name': 'Mua sắm', 'amount': 900000, 'count': 4},
        ],
        'top_income': [{'name': 'Thưởng', 'amount': 4500000, 'count': 1}],
      },
      {
        'id': null, 'name': 'Chung', 'income': 0, 'expense': 1620000, 'net': -1620000,
        'pending': 0, 'pending_count': 0, 'count': 0, 'expense_share': 8.6, 'income_share': 0,
        'top_expense': [], 'top_income': [],
      },
    ],
    'total': {'income': 36500000, 'expense': 18820000, 'pending': 1500000, 'count': 23, 'net': 17680000},
  },
  'over_budget': [_line(7, 1200000, 1450000), _line(11, 3000000, 4350000)],
  'trend': [
    for (final (m, i, e) in [(7, 34, 22), (8, 34.5, 26), (9, 36, 21), (10, 34, 24.5), (11, 38, 29), (12, 36.5, 18.8)])
      {'year': 2026, 'month': m, 'income': i * 1e6, 'expense': e * 1e6},
  ],
};

Map<String, dynamic> _rec(int id, String name, int catId, int amount, int day, bool paid, {String method = 'bank'}) => {
  'id': id,
  'name': name,
  'category_id': catId,
  'amount': '$amount.00',
  'day_of_month': day,
  'payment_method': method,
  'category': categories.firstWhere((c) => c['id'] == catId),
  'account': accounts[1],
  'credit_card': null,
  'due_date': '2026-12-${day.toString().padLeft(2, '0')}',
  'paid': paid,
  'end_period': null,
  'entered': paid,
  'transaction': paid ? {'amount': '$amount.00'} : null,
};

final recurring = {
  'items': [
    _rec(1, 'Học phí bé Na', 5, 6500000, 1, true),
    _rec(2, 'Internet FPT', 4, 300000, 5, true),
    _rec(3, 'Tiền điện', 2, 1500000, 10, false),
    _rec(4, 'Bảo hiểm nhân thọ', 8, 1200000, 15, false),
  ],
  'planned_total': 9500000,
  'paid_total': 6800000,
  'paid_count': 2,
};

final groupSummary = {
  'id': 1,
  'name': 'Đi về Tết',
  'planned_amount': '15000000.00',
  'actual_amount': 6950000,
  'items_count': 3,
  'first_date': '2026-12-01',
  'last_date': '2026-12-02',
  'status': 'open',
  'note': 'Về quê ăn Tết 5 ngày',
};

final fixtures = <String, dynamic>{
  'recurring-expenses': recurring,
  'recurring-expenses/all': recurring['items'],
  'expense-groups': [
    groupSummary,
    {
      'id': 2,
      'name': 'Sửa nhà bếp',
      'planned_amount': '30000000.00',
      'actual_amount': 32500000,
      'items_count': 6,
      'first_date': '2026-10-05',
      'status': 'closed',
    },
  ],
  'expense-groups/1': {
    ...groupSummary,
    'transactions': [
      for (final t in transactions['data']!)
        if (t['expense_group_id'] == 1) t,
    ],
    'by_category': [
      {'name': 'Mua sắm', 'total': 4200000},
      {'name': 'Xăng xe', 'total': 1800000},
      {'name': 'Ăn uống', 'total': 950000},
    ],
  },
  '': family,
  'dashboard': dashboard,
  'reports/year': yearReport,
  'categories': categories,
  'accounts': accounts,
  'credit-cards': cards,
  'loans': loans,
  'transactions': transactions,
  'remaining': [],
  'assets': {
    'data': [],
    'totals': {'original_value': 0, 'current_value': 0, 'profit': 0},
  },
};

Map<String, dynamic> _pa(num p, num? a) => {'planned': p, 'actual': a, 'difference': a == null ? null : a - p};

final yearReport = {
  'year': 2026,
  'status': 'current',
  'from': '2026-01-01',
  'to': '2026-12-31',
  'actual_until': '2026-12-31',
  'scope': 'Kế hoạch = kế hoạch từng tháng. Thực tế = giao dịch đã thanh toán.',
  'totals': {
    'income': _pa(430000000, 412500000),
    'expense': _pa(270000000, 281300000),
    'net': _pa(160000000, 131200000),
    'remaining': _pa(15000000, 12500000),
    'accumulation': _pa(60000000, 66000000),
  },
  'months': [
    for (final (m, i, e) in [
      (1, 33.5, 21), (2, 34, 25.4), (3, 34, 22.1), (4, 35, 23), (5, 34, 20.5), (6, 36, 24.8),
      (7, 34, 22), (8, 34.5, 26), (9, 36, 21), (10, 34, 24.5), (11, 38, 29), (12, 36.5, 18.8),
    ])
      {
        'month': m,
        'status': m == 12 ? 'current' : 'past',
        'income': _pa(36e6, i * 1e6),
        'expense': _pa(22.5e6, e * 1e6),
        'net': _pa(13.5e6, (i - e) * 1e6),
        'remaining': _pa(15e6, (10 + m * 0.2) * 1e6),
        'accumulation': _pa(m * 5e6, m * 5.5e6),
      },
  ],
  'expense_categories': [
    {'category_id': 1, 'name': 'Ăn uống', ..._pa(72000000, 76500000)},
    {'category_id': 2, 'name': 'Học phí', ..._pa(78000000, 78000000)},
    {'category_id': 3, 'name': 'Mua sắm', ..._pa(36000000, 41200000)},
    {'category_id': 4, 'name': 'Xăng xe', ..._pa(18000000, 16400000)},
  ],
  'income_categories': [
    {'category_id': 9, 'name': 'Lương', ..._pa(384000000, 384000000)},
    {'category_id': 10, 'name': 'Thưởng', ..._pa(46000000, 28500000)},
  ],
  'by_member': dashboard['by_member'],
};
