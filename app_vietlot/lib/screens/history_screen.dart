import 'package:flutter/material.dart';

import '../core/format.dart';
import '../widgets/common.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _ctrl = TextEditingController();
  Set<int> filter = {};
  int limit = 100;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    setState(() {
      filter = RegExp(r'\d+').allMatches(v).map((m) => int.parse(m.group(0)!)).toSet();
      limit = 100;
    });
  }

  @override
  Widget build(BuildContext context) {
    return TabPage(
      title: 'Lịch sử',
      builder: (context, a) {
        final cs = Theme.of(context).colorScheme;
        final all = a.history.reversed.where((d) => filter.every(d.main.contains)).toList();
        final shown = all.take(limit).toList();
        return [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: TextField(
              controller: _ctrl,
              onChanged: _onChanged,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                hintText: 'Lọc kỳ có chứa các số, vd: 7 15 23',
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                suffixIcon: filter.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _ctrl.clear();
                          _onChanged('');
                        },
                      ),
              ),
            ),
          ),
          SectionHeader(filter.isEmpty ? 'Các kỳ quay gần nhất' : '${all.length} kỳ có ${filter.map(two).join(', ')}'),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(child: Text('Không có kỳ nào', style: TextStyle(color: cs.onSurfaceVariant))),
            )
          else
            SectionCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, d) in shown.indexed) ...[
                    if (i > 0) const Divider(indent: 16),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(fmtDrawId(d.id), style: const TextStyle(fontWeight: FontWeight.w700)),
                              const Spacer(),
                              Text(fmtDateW(d.date), style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          BallRow(
                            numbers: d.main,
                            special: d.special,
                            size: 34,
                            highlight: filter.isEmpty ? null : filter,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (all.length > shown.length)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Center(
                child: OutlinedButton(
                  onPressed: () => setState(() => limit += 100),
                  child: Text('Xem thêm (${all.length - shown.length} kỳ)'),
                ),
              ),
            ),
        ];
      },
    );
  }
}
