import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import '../widgets/details_editor.dart';
import '../widgets/receipt_image.dart';
import '../widgets/responsive.dart';

/// Kết quả màn xác nhận: thông tin đã duyệt để điền vào form giao dịch, hoặc yêu cầu quét lại.
class ReceiptConfirmResult {
  const ReceiptConfirmResult({
    required this.total,
    required this.date,
    required this.description,
    required this.referenceNo,
    required this.note,
    required this.categoryId,
    required this.items,
    this.internalTransfer = false,
  }) : rescan = false;

  const ReceiptConfirmResult.rescan()
    : rescan = true,
      total = null,
      date = null,
      description = null,
      referenceNo = null,
      note = null,
      categoryId = null,
      internalTransfer = false,
      items = const [];

  final bool rescan;
  final double? total;

  /// null = không đọc được ngày hợp lệ (giữ ngày đang có trong form).
  final DateTime? date;
  final String? description;
  final String? referenceNo;
  final String? note;
  final int? categoryId;
  final List<Map<String, dynamic>> items;

  /// Ghi là chuyển khoản nội bộ (giữa các tài khoản trong nhà) thay vì khoản chi.
  final bool internalTransfer;
}

/// Màn xác nhận sau khi AI đọc ảnh hóa đơn / ảnh chụp màn hình chuyển khoản:
/// xem lại ảnh, các dòng chi tiết, tổng tiền; sửa nếu cần rồi bấm "Xác nhận" để điền vào giao dịch.
class ReceiptConfirmScreen extends StatefulWidget {
  const ReceiptConfirmScreen({super.key, required this.data, required this.categories, required this.kind});

  /// Kết quả từ `scanReceipt` (kèm `image_bytes`).
  final Map<String, dynamic> data;

  /// Danh mục cùng loại (thu / chi) để chọn.
  final List categories;
  final String kind;

  @override
  State<ReceiptConfirmScreen> createState() => _ReceiptConfirmScreenState();
}

class _ReceiptConfirmScreenState extends State<ReceiptConfirmScreen> {
  final _form = GlobalKey<FormState>();
  final _total = TextEditingController();
  final _desc = TextEditingController();
  final _ref = TextEditingController();
  final _note = TextEditingController();
  late final DetailLines _lines;
  late DateTime _date;

  /// Ngày đọc được từ ảnh có hợp lệ không (không ở tương lai, không quá 1 năm).
  late bool _dateRead;
  int? _categoryId;

  /// Người chuyển = người nhận → mặc định ghi là chuyển khoản nội bộ (không tính là chi).
  late bool _internal;

  /// AI thấy tên người chuyển và người nhận trùng nhau (chỉ gợi ý với khoản chi).
  bool get _selfTransfer => _isTransfer && widget.kind == 'expense' && _d['self_transfer'] == true;

  Map<String, dynamic> get _d => widget.data;
  bool get _isTransfer => _d['doc_type'] == 'transfer';
  Uint8List? get _image => _d['image_bytes'] as Uint8List?;
  Color get _color => widget.kind == 'income' ? AppColors.income : AppColors.expense;

  @override
  void initState() {
    super.initState();
    if (_d['total'] != null) _total.text = moneyInput(_d['total']);
    _total.addListener(() => setState(() {}));
    final desc = (_d['description'] ?? _d['merchant'])?.toString().trim() ?? '';
    _desc.text = desc;
    _ref.text = _d['reference_no']?.toString() ?? '';
    final noteParts = [
      if ((_d['transfer_note'] ?? '').toString().isNotEmpty) 'Nội dung CK: ${_d['transfer_note']}',
      if ((_d['bank'] ?? '').toString().isNotEmpty) 'Ngân hàng / ví: ${_d['bank']}',
    ];
    _note.text = noteParts.join('\n');
    _lines = DetailLines(_d['items']);
    final d = DateTime.tryParse(_d['date']?.toString() ?? '');
    final now = DateTime.now();
    _dateRead = d != null && !d.isAfter(now) && now.difference(d).inDays < 366;
    _date = _dateRead ? d! : now;
    final cat = _d['category_id'];
    if (cat != null && widget.categories.any((c) => c['id'] == cat)) _categoryId = cat as int;
    _internal = _selfTransfer;
    if (_internal && (_d['receiver_name'] ?? '').toString().isNotEmpty) {
      _desc.text = 'Chuyển tiền sang ${_d['bank'] ?? 'tài khoản khác'}';
    }
  }

  @override
  void dispose() {
    for (final c in [_total, _desc, _ref, _note]) {
      c.dispose();
    }
    for (final (a, b) in _lines.rows) {
      a.dispose();
      b.dispose();
    }
    super.dispose();
  }

  void _confirm() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      ReceiptConfirmResult(
        total: parseMoney(_total.text)?.roundToDouble(),
        date: _dateRead ? _date : null,
        description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
        referenceNo: _ref.text.trim().isEmpty ? null : _ref.text.trim(),
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        categoryId: _internal ? null : _categoryId,
        items: _lines.body ?? const [],
        internalTransfer: _internal,
      ),
    );
  }

  void _viewImage() {
    final img = _image;
    if (img != null) showImageViewer(context, img);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isTransfer ? 'Xác nhận chuyển khoản' : 'Xác nhận hóa đơn')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                  onPressed: () => Navigator.pop(context, const ReceiptConfirmResult.rescan()),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Quét lại'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _color, minimumSize: const Size.fromHeight(54)),
                  onPressed: _confirm,
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Xác nhận'),
                ),
              ),
            ],
          ),
        ),
      ),
      body: ContentWidth(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _header(),
              if (_selfTransfer) _selfTransferCard(),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: InfoNote('AI có thể đọc sai — kiểm tra lại số tiền, ngày và các dòng trước khi xác nhận.'),
              ),
              _info(),
              if (!_isTransfer || !_lines.isEmpty)
                SectionCard(
                  title: 'Chi tiết hóa đơn',
                  icon: Icons.list_alt_rounded,
                  padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                  child: DetailsEditor(
                    _lines,
                    hint: _lines.isEmpty ? 'không đọc được dòng nào' : '${_lines.rows.length} dòng',
                    onChanged: () => setState(() {}),
                  ),
                ),
              _totalSection(),
            ],
          ),
        ),
      ),
    );
  }

  /// Ảnh thu nhỏ + loại chứng từ + bên bán / người nhận + số tiền lớn.
  Widget _header() {
    final cs = Theme.of(context).colorScheme;
    final img = _image;
    final merchant = _d['merchant']?.toString().trim() ?? '';
    final total = parseMoney(_total.text);
    final party = _isTransfer ? (widget.kind == 'income' ? 'Người chuyển' : 'Người nhận') : 'Cửa hàng';
    final sender = _d['sender_name']?.toString() ?? '';
    return SectionCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (img != null)
            GestureDetector(
              onTap: _viewImage,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.memory(img, width: 84, height: 112, fit: BoxFit.cover),
              ),
            ),
          if (img != null) const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: ShapeDecoration(color: _color.withValues(alpha: .12), shape: const StadiumBorder()),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isTransfer ? Icons.swap_horiz_rounded : Icons.receipt_long_rounded,
                        size: 15,
                        color: _color,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _isTransfer ? 'Chuyển khoản' : 'Hóa đơn',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _color),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                if (_isTransfer && widget.kind == 'expense' && sender.isNotEmpty)
                  Text(
                    'Từ $sender',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                  ),
                Text(party, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                Text(
                  merchant.isEmpty ? '—' : merchant,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -.3),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    total == null ? 'Chưa có số tiền' : money(total),
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.6,
                      color: total == null ? cs.error : _color,
                    ),
                  ),
                ),
                if (img != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('Chạm ảnh để xem lớn', style: TextStyle(fontSize: 11.5, color: cs.outline)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Gợi ý: chuyển giữa các tài khoản của chính mình → ghi là chuyển khoản nội bộ.
  Widget _selfTransferCard() {
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      color: cs.primary.withValues(alpha: .08),
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: Icon(Icons.sync_alt_rounded, color: cs.primary),
        title: const Text('Ghi là chuyển khoản nội bộ', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: const Text(
          'Người chuyển và người nhận cùng tên — có vẻ bạn chuyển giữa các tài khoản của mình, không tính là khoản chi.',
          style: TextStyle(fontSize: 12.5),
        ),
        value: _internal,
        onChanged: (v) => setState(() => _internal = v),
      ),
    );
  }

  Widget _info() {
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      title: 'Thông tin',
      icon: Icons.info_outline_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _desc,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Nội dung', prefixIcon: Icon(Icons.notes_rounded)),
          ),
          const SizedBox(height: 12),
          DateField(
            label: _dateRead ? 'Ngày giao dịch' : 'Ngày giao dịch (không đọc được, dùng hôm nay)',
            value: _date,
            onChanged: (d) => setState(() {
              _date = d;
              _dateRead = true;
            }),
          ),
          if (!_internal) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              initialValue: _categoryId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Phân loại', prefixIcon: Icon(Icons.category_rounded)),
              items: [
                DropdownMenuItem<int?>(
                  value: null,
                  child: Text('Chưa chọn', style: TextStyle(color: cs.onSurfaceVariant)),
                ),
                for (final c in widget.categories)
                  DropdownMenuItem<int?>(
                    value: c['id'] as int,
                    child: Row(
                      children: [
                        Icon(categoryIcon(c['name'], type: widget.kind), size: 18, color: colorFor(c['name'])),
                        const SizedBox(width: 8),
                        Expanded(child: Text(c['name'], overflow: TextOverflow.ellipsis)),
                      ],
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: _ref,
            decoration: InputDecoration(
              labelText: _isTransfer ? 'Mã giao dịch' : 'Số hóa đơn',
              prefixIcon: const Icon(Icons.tag_rounded),
            ),
          ),
          if (_isTransfer || _note.text.isNotEmpty) ...[
            const SizedBox(height: 12),
            TextFormField(
              controller: _note,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.sticky_note_2_outlined)),
            ),
          ],
        ],
      ),
    );
  }

  /// Tổng tiền (sửa được) + so khớp với tổng các dòng chi tiết.
  Widget _totalSection() {
    final cs = Theme.of(context).colorScheme;
    final total = parseMoney(_total.text);
    final linesTotal = _lines.total;
    final mismatch = !_lines.isEmpty && linesTotal > 0 && total != null && (linesTotal - total).abs() >= 1;
    return SectionCard(
      title: _isTransfer ? 'Số tiền chuyển' : 'Tổng hóa đơn',
      icon: Icons.payments_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MoneyField(
            controller: _total,
            label: _isTransfer ? 'Số tiền' : 'Tổng tiền',
            icon: Icons.attach_money_rounded,
          ),
          if (!_lines.isEmpty) ...[
            const SizedBox(height: 10),
            KV('Tổng các dòng chi tiết', money(linesTotal), icon: Icons.functions_rounded),
          ],
          if (mismatch)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.warning),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Lệch ${money((linesTotal - total).abs())} so với tổng (có thể do giảm giá, VAT, phí).',
                        style: TextStyle(fontSize: 12.5, color: cs.onSurface),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _total.text = moneyInput(linesTotal)),
                      child: const Text('Dùng tổng dòng'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
