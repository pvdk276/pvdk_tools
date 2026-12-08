import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../core/theme.dart';

/// Ô nhập số tiền có dấu (cho phép số âm), định dạng nghìn.
class SignedMoneyFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final negative = newValue.text.trimLeft().startsWith('-');
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    final body = digits.isEmpty ? '' : moneyInput(int.tryParse(digits) ?? 0);
    final text = '${negative ? '-' : ''}$body';
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Danh sách dòng chi tiết ghi chú (tên + số tiền, được âm). Chỉ để ghi chú, không ảnh hưởng số tiền.
class DetailLines {
  DetailLines([dynamic initial]) {
    for (final d in List.from(initial ?? const [])) {
      add(d['name'] ?? '', d['amount']);
    }
  }

  final List<(TextEditingController, TextEditingController)> rows = [];

  void add([String name = '', dynamic amount]) {
    final a = amount == null ? '' : '${toNum(amount) < 0 ? '-' : ''}${moneyInput(toNum(amount).abs())}';
    rows.add((TextEditingController(text: name), TextEditingController(text: a)));
  }

  bool get isEmpty => rows.isEmpty;

  double get total => rows.fold<double>(0, (t, d) => t + (parseMoney(d.$2.text) ?? 0));

  /// Dòng có nội dung (bỏ dòng trống) để gửi lên máy chủ; rỗng → null.
  List<Map<String, dynamic>>? get body {
    final list = [
      for (final (name, amount) in rows)
        if (name.text.trim().isNotEmpty || parseMoney(amount.text) != null)
          {'name': name.text.trim().isEmpty ? null : name.text.trim(), 'amount': parseMoney(amount.text) ?? 0},
    ];
    return list.isEmpty ? null : list;
  }
}

/// Khung nhập chi tiết ghi chú: các dòng tên + số tiền, nút thêm dòng, tự tính tổng.
class DetailsEditor extends StatefulWidget {
  const DetailsEditor(this.lines, {super.key, this.hint = 'không ảnh hưởng số tiền', this.onChanged});

  final DetailLines lines;
  final String hint;

  /// Gọi khi thêm / xóa dòng hoặc đổi số tiền (vd để màn cha tính lại tổng).
  final VoidCallback? onChanged;

  @override
  State<DetailsEditor> createState() => _DetailsEditorState();
}

class _DetailsEditorState extends State<DetailsEditor> {
  void _update(VoidCallback fn) {
    setState(fn);
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rows = widget.lines.rows;
    final total = widget.lines.total;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Row(
            children: [
              Icon(Icons.list_alt_rounded, size: 20, color: cs.onSurfaceVariant),
              const SizedBox(width: 10),
              const Text('Chi tiết', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(widget.hint, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ),
            ],
          ),
        ),
        for (var i = 0; i < rows.length; i++)
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: rows[i].$1,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Tên', isDense: true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: rows[i].$2,
                  textAlign: TextAlign.end,
                  keyboardType: const TextInputType.numberWithOptions(signed: true),
                  inputFormatters: [SignedMoneyFormatter()],
                  onChanged: (_) => _update(() {}),
                  decoration: const InputDecoration(labelText: 'Số tiền', isDense: true, suffixText: '₫'),
                ),
              ),
              IconButton(
                tooltip: 'Xóa dòng',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 18, color: cs.outline),
                onPressed: () => _update(() => rows.removeAt(i)),
              ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              TextButton.icon(
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Thêm dòng'),
                onPressed: () => _update(widget.lines.add),
              ),
              const Spacer(),
              if (rows.isNotEmpty)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Tổng  ',
                            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                          ),
                          TextSpan(
                            text: money(total),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              color: total < 0 ? AppColors.expense : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
