import 'package:flutter/material.dart';

import '../core/format.dart';
import 'common.dart';

/// Một mức lãi suất theo tháng: áp dụng cho các kỳ có ngày đến hạn từ tháng này trở đi.
class RatePeriodInput {
  RatePeriodInput({required this.month, String rate = '', String note = ''})
    : rate = TextEditingController(text: rate),
      note = TextEditingController(text: note);

  DateTime month;
  final TextEditingController rate;
  final TextEditingController note;

  factory RatePeriodInput.fromJson(dynamic j) => RatePeriodInput(
    month: DateTime.parse(j['effective_from']),
    rate: '${toNum(j['annual_rate'])}',
    note: j['note'] ?? '',
  );

  Map<String, dynamic> toJson() => {
    'effective_from': dateIso(DateTime(month.year, month.month)),
    'annual_rate': double.tryParse(rate.text.replaceAll(',', '.')),
    'note': note.text.trim().isEmpty ? null : note.text.trim(),
  };
}

/// Danh sách lãi suất theo tháng, thêm/xóa dòng.
class RatePeriodsEditor extends StatefulWidget {
  const RatePeriodsEditor({super.key, required this.items, this.defaultMonth});

  final List<RatePeriodInput> items;
  final DateTime? defaultMonth;

  @override
  State<RatePeriodsEditor> createState() => _RatePeriodsEditorState();
}

class _RatePeriodsEditorState extends State<RatePeriodsEditor> {
  Future<void> _pickMonth(RatePeriodInput item) async {
    final d = await showDatePicker(
      context: context,
      initialDate: item.month,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDatePickerMode: DatePickerMode.year,
      helpText: 'Chọn tháng áp dụng',
    );
    if (d != null) setState(() => item.month = DateTime(d.year, d.month));
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items..sort((a, b) => a.month.compareTo(b.month));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 110,
                  child: InkWell(
                    onTap: () => _pickMonth(item),
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Từ tháng'),
                      child: Text(monthVn(item.month)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 80,
                  child: TextFormField(
                    controller: item.rate,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Lãi %/năm'),
                    validator: (v) => double.tryParse((v ?? '').replaceAll(',', '.')) == null ? 'Nhập số' : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    controller: item.note,
                    decoration: const InputDecoration(labelText: 'Ghi chú'),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () => setState(() => widget.items.remove(item)),
                ),
              ],
            ),
          ),
        if (items.isEmpty) const InfoNote('Chưa thiết lập: dùng một mức lãi suất cho toàn bộ khoản vay.'),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Thêm mức lãi theo tháng'),
            onPressed: () => setState(() {
              final last = items.isNotEmpty ? items.last.month : (widget.defaultMonth ?? DateTime.now());
              widget.items.add(
                RatePeriodInput(
                  month: items.isNotEmpty ? DateTime(last.year, last.month + 12) : DateTime(last.year, last.month),
                  rate: items.isNotEmpty ? items.last.rate.text : '',
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}
