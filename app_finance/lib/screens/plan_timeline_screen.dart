import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/ai_assistant.dart';
import '../widgets/ai_guide.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import '../widgets/year_goal.dart';
import 'transactions_screen.dart';
import 'year_report_screen.dart';

/// Timeline tóm tắt theo năm và tháng tài chính: Thu, Chi (gồm thẻ), Vay, Còn lại, Tích lũy trong tháng,
/// Tích lũy (lũy kế), Tổng tài sản. Tháng hiện tại viền xanh lá; tháng có ghi chú nền vàng nhạt + biểu tượng ghi chú.
///
/// Cuộn mượt cho danh sách dài:
///  - mỗi tháng có chiều cao cố định (SliverFixedExtentList) → không phải đo từng ô, nhảy tới năm/tháng tức thì;
///  - dữ liệu tải lười theo năm khi năm đó sắp hiện ra, ô chờ giữ đúng chiều cao nên danh sách không bị giật;
///  - tiêu đề năm ghim trên cùng, thanh cuộn kéo được, chip chọn năm và nút "Tháng này" để nhảy nhanh.
class PlanTimelineScreen extends StatefulWidget {
  const PlanTimelineScreen({super.key, this.embedded = false, this.focus});

  /// Tháng cần cuộn tới khi mở (vd. tháng đang xem ở màn Kế hoạch); null = tháng hiện tại.
  final DateTime? focus;

  /// Thành viên: timeline là nội dung tab Kế hoạch (không mở/đóng như màn con), nút góc phải mở Báo cáo năm.
  final bool embedded;

  @override
  State<PlanTimelineScreen> createState() => _PlanTimelineScreenState();
}

class _PlanTimelineScreenState extends State<PlanTimelineScreen> with SingleTickerProviderStateMixin {
  static const _headerH = 52.0;
  static const _itemH = 234.0;

  /// Thẻ mục tiêu + ghi chú năm ở đầu mỗi năm (chiều cao cố định để tính vị trí cuộn).
  static const _goalH = 168.0;
  static const _yearH = _headerH + _goalH + 12 * _itemH;

  /// Mặc định hiện năm nay + 4 năm tới; năm trước (có dữ liệu) mở thêm bằng nút "Năm trước".
  static const _futureYears = 4;

  late final TabController _tab = TabController(length: 2, vsync: this)..addListener(_onTab);
  final Map<int, Map> _data = {};
  final Set<int> _pending = {};

  /// Năm cần tính lại (bỏ qua cache 24h của server) ở lần tải kế tiếp — sau khi bấm nút tải lại.
  final Set<int> _forceRefresh = {};
  final ValueNotifier<int> _visibleYear = ValueNotifier(DateTime.now().year);
  ScrollController? _scroll;
  List<int> _years = [];

  /// Năm có dữ liệu sớm nhất (để mở thêm năm trước).
  int? _firstYear;
  DateTime? _current;
  Object? _error;
  int? _revision;

  /// Bộ lọc thành viên đang áp dụng (null = cả nhà).
  int? _member;

  bool get _actual => _tab.index == 1;

  /// Tên màn hình cho trợ lý: timeline mở riêng, hoặc nằm trong tab Kế hoạch (thành viên).
  String get _aiScreen => widget.embedded ? 'plan' : 'timeline';

  @override
  void initState() {
    super.initState();
    if (!widget.embedded) AiScreen.push('timeline');
    AiNudges.register(_aiScreen, _aiNudges);
  }

  /// Lời nhắc của trợ lý từ số liệu đang hiện: cảnh báo tháng sắp thiếu tiền, nhận xét tháng này,
  /// tháng sau, các tháng kế hoạch thay đổi nhiều so với tháng trước. Bấm → cuộn tới tháng đó và hỏi trợ lý.
  List<AiNudge> _aiNudges() {
    final cur = _current;
    if (cur == null) return const [];
    DateTime add(DateTime d, int n) => DateTime(d.year, d.month + n);
    String label(DateTime d) => '${d.month}/${d.year}';
    Map? monthOf(DateTime d) {
      final y = _data[d.year];
      if (y == null) {
        _ensure(d.year);
        return null;
      }
      return Map.from(List.from(y['months'])[d.month - 1] as Map);
    }

    final out = <AiNudge>[];
    for (var i = 1; i <= 6; i++) {
      final d = add(cur, i);
      final rem = toNum(monthOf(d)?['planned']?['remaining']);
      if (rem < 0) {
        out.add(
          AiNudge(
            id: 'tl_neg_${d.year}_${d.month}',
            message: '⚠️ Tháng ${label(d)} dự kiến thiếu ${moneyShort(-rem)}. Xem cách xử lý nhé?',
            question:
                'Theo kế hoạch, tháng ${label(d)} mình bị thiếu ${money(-rem)}. Vì sao vậy và mình nên chuẩn bị thế nào?',
            onTap: () => _jump(d.year, d.month),
          ),
        );
        break;
      }
    }
    final now = monthOf(cur);
    if (now != null) {
      final planned = toNum(now['planned']?['expense']);
      final spent = toNum(now['actual']?['expense']);
      out.add(
        AiNudge(
          id: 'tl_this',
          message: planned > 0
              ? 'Tháng này bạn đã chi ${(spent / planned * 100).round()}% kế hoạch. Nghe nhận xét nhé? 📊'
              : 'Mình nhận xét nhanh tháng ${label(cur)} cho bạn nhé? 📊',
          question:
              'Nhận xét giúp mình tháng tài chính ${label(cur)}: thu chi so với kế hoạch thế nào, từ giờ đến cuối tháng mình nên làm gì?',
          onTap: () => _jump(cur.year, cur.month),
        ),
      );
    }
    final nextD = add(cur, 1);
    final next = monthOf(nextD);
    if (next != null) {
      out.add(
        AiNudge(
          id: 'tl_next',
          message:
              'Tháng sau (${label(nextD)}) dự kiến còn lại ${moneyShort(next['planned']?['remaining'])}. Xem trước nhé? 🔭',
          question: 'Nhận xét kế hoạch tháng sau ${label(nextD)}: thu, chi, còn lại có ổn không, mình cần chuẩn bị gì?',
          onTap: () => _jump(nextD.year, nextD.month),
        ),
      );
    }
    // Tháng có kế hoạch thay đổi nhiều so với tháng trước (6 tháng tới, tối đa 2 tháng).
    const names = {'income': 'thu', 'expense': 'chi', 'loan': 'trả vay'};
    var changes = 0;
    for (var i = 1; i <= 6 && changes < 2; i++) {
      final d = add(cur, i);
      final m = monthOf(d)?['planned'];
      final prev = monthOf(add(d, -1))?['planned'];
      if (m == null || prev == null) continue;
      final base = [toNum(prev['income']), toNum(prev['expense'])].reduce((a, b) => a > b ? a : b);
      final threshold = base * .15 > 1e6 ? base * .15 : 1e6;
      String? key;
      var diff = 0.0;
      for (final k in names.keys) {
        final v = toNum(m[k]) - toNum(prev[k]);
        if (v.abs() >= threshold && v.abs() > diff.abs()) {
          key = k;
          diff = v;
        }
      }
      if (key == null) continue;
      changes++;
      final dir = diff > 0 ? 'tăng' : 'giảm';
      out.add(
        AiNudge(
          id: 'tl_chg_${d.year}_${d.month}',
          message: 'Tháng ${label(d)} kế hoạch ${names[key]} $dir ${moneyShort(diff.abs())} so với tháng trước 👀',
          question:
              'Vì sao tháng ${label(d)} kế hoạch ${names[key]} $dir ${money(diff.abs())} so với tháng trước? Mình cần chuẩn bị gì?',
          onTap: () => _jump(d.year, d.month),
        ),
      );
    }
    return out;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.watch<AppState>();
    if (_revision != s.revision || _member != s.memberFilter) {
      final first = _revision == null;
      _revision = s.revision;
      _member = s.memberFilter;
      if (first) {
        _init(s);
      } else {
        // Dữ liệu thay đổi: tải lại các năm đã xem, giữ vị trí cuộn.
        final loaded = _data.keys.toList();
        _data.clear();
        loaded.forEach(_ensure);
      }
    }
  }

  @override
  void dispose() {
    if (!widget.embedded) AiScreen.pop('timeline');
    AiNudges.unregister(_aiScreen, _aiNudges);
    _tab.dispose();
    _scroll?.dispose();
    _visibleYear.dispose();
    super.dispose();
  }

  void _onTab() {
    if (!_tab.indexIsChanging) setState(() {});
  }

  /// Tải năm hiện tại để biết tháng hiện tại và năm có dữ liệu sớm nhất, rồi dựng danh sách
  /// tại tháng [PlanTimelineScreen.focus] (nếu có) hoặc tháng hiện tại.
  Future<void> _init(AppState s) async {
    _error = null;
    final p = s.currentPeriod;
    try {
      final d = await _fetch(s, p.year);
      if (!mounted) return;
      final cur = d['current'];
      final cy = cur['year'] as int;
      final cm = cur['month'] as int;
      final firstYear = (d['first_year'] as int?) ?? cy;
      final focus = widget.focus ?? DateTime(cy, cm);
      // Danh sách năm luôn chứa năm của tháng cần cuộn tới (kể cả năm trước hoặc xa hơn 4 năm tới).
      final from = focus.year < cy ? focus.year : cy;
      final to = focus.year > cy + _futureYears ? focus.year : cy + _futureYears;
      final years = [for (var y = from; y <= to; y++) y];
      _data[p.year] = d;
      _visibleYear.value = focus.year;
      _scroll = ScrollController(initialScrollOffset: _offsetOf(years, focus.year, focus.month))
        ..addListener(_onScroll);
      setState(() {
        _current = DateTime(cy, cm);
        _years = years;
        _firstYear = firstYear;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<Map> _fetch(AppState s, int year, {bool refresh = false}) async => Map.from(
    await s.api.get(
      s.api.f('reports/timeline'),
      // Lọc thành viên: timeline chỉ phần của người đó.
      query: {'year': year, if (refresh) 'refresh': 1, 'member_id': ?s.memberFilter},
    ) as Map,
  );

  /// Nút tải lại: tính lại mọi năm (năm đang hiện tải ngay, năm khác khi cuộn tới).
  void _reload() {
    if (_years.isEmpty) return;
    _forceRefresh.addAll(_years);
    final shown = _data.keys.toList();
    setState(_data.clear);
    shown.forEach(_ensure);
  }

  /// Tải dữ liệu một năm nếu chưa có (gọi khi ô của năm đó được dựng).
  void _ensure(int year) {
    if (_data.containsKey(year) || _pending.contains(year)) return;
    _pending.add(year);
    final s = context.read<AppState>();
    final refresh = _forceRefresh.remove(year);
    // Có thể đang trong build (didChangeDependencies) → cập nhật nút tải lại sau frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
    final member = _member;
    _fetch(s, year, refresh: refresh)
        .then((d) {
          // Đã đổi bộ lọc thành viên trong lúc tải → bỏ kết quả cũ.
          if (mounted && member == _member) setState(() => _data[year] = d);
        })
        .catchError((Object e) {
          if (mounted) showError(context, e);
        })
        .whenComplete(() {
          _pending.remove(year);
          if (!mounted) return;
          setState(() {});
          if (member != _member) _ensure(year);
        });
  }

  /// Vị trí cuộn để tháng [month] của năm [year] nằm ngay dưới tiêu đề năm (đang ghim);
  /// không có tháng → đầu năm (thẻ mục tiêu).
  double _offsetOf(List<int> years, int year, [int? month]) {
    final i = years.indexOf(year);
    if (i < 0) return 0;
    return i * _yearH + (month == null ? 0 : _goalH + (month - 1) * _itemH);
  }

  void _onScroll() {
    final c = _scroll!;
    final i = (c.offset / _yearH).floor().clamp(0, _years.length - 1);
    _visibleYear.value = _years[i];
  }

  void _jump(int year, [int? month]) {
    final c = _scroll;
    if (c == null || !c.hasClients) return;
    final target = _offsetOf(_years, year, month).clamp(0.0, c.position.maxScrollExtent);
    // Xa thì nhảy thẳng (không cuộn qua hàng nghìn px), gần thì cuộn mượt.
    if ((target - c.offset).abs() > _yearH * 1.5) {
      c.jumpTo(target);
    } else {
      c.animateTo(target, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
    }
  }

  void _addYear() => setState(() => _years = [..._years, _years.last + 1]);

  /// Mở thêm năm trước ở đầu danh sách; giữ nguyên vị trí đang xem.
  void _addPastYear() {
    final c = _scroll;
    setState(() => _years = [_years.first - 1, ..._years]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (c != null && c.hasClients) c.jumpTo(c.offset + _yearH);
    });
  }

  bool get _hasPastYear => _firstYear != null && _years.isNotEmpty && _firstYear! < _years.first;

  /// Màn hình lớn: Kế hoạch và Thực tế song song 2 cột (không cần tab).
  bool _split = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        _split = SplitView.isSplit(c);
        return _build(context);
      },
    );
  }

  Widget _build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget columnLabel(String text) => Expanded(
      child: Center(
        child: Text(
          text,
          style: TextStyle(fontWeight: FontWeight.w700, color: cs.primary),
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.embedded ? 'Kế hoạch' : 'Timeline'),
        actions: [
          // Lọc theo thành viên: thẻ mục tiêu năm hiện mục tiêu riêng của người đó.
          const MemberFilterButton(),
          if (widget.embedded)
            IconButton(
              tooltip: 'Báo cáo năm',
              icon: const Icon(Icons.insights_rounded),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => YearReportScreen(year: _visibleYear.value)),
              ),
            ),
          if (_pending.isNotEmpty)
            const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            IconButton(
              tooltip: 'Tải lại (số liệu được lưu tạm 24 giờ)',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _scroll == null ? null : _reload,
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(100),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Container(
                  height: 42,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(30),
                  ),
                  padding: const EdgeInsets.all(4),
                  child: _split
                      ? ContentWidth(
                          maxWidth: Breakpoints.splitContent,
                          child: Row(children: [columnLabel('Kế hoạch'), columnLabel('Thực tế')]),
                        )
                      : TabBar(
                          controller: _tab,
                          tabs: const [
                            Tab(height: 34, text: 'Kế hoạch'),
                            Tab(height: 34, text: 'Thực tế'),
                          ],
                        ),
                ),
              ),
              SizedBox(
                height: 46,
                child: ValueListenableBuilder<int>(
                  valueListenable: _visibleYear,
                  builder: (context, visible, _) => ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    children: [
                      if (_hasPastYear)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ActionChip(
                            avatar: const Icon(Icons.history_rounded, size: 18),
                            label: Text('${_years.first - 1}'),
                            tooltip: 'Xem năm trước',
                            visualDensity: VisualDensity.compact,
                            onPressed: _addPastYear,
                          ),
                        ),
                      for (final y in _years)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text('$y'),
                            selected: y == visible,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => _jump(y),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: _current == null
          ? null
          : FloatingActionButton.extended(
              heroTag: 'timeline-now',
              onPressed: () => _jump(_current!.year, _current!.month),
              icon: const Icon(Icons.today_rounded),
              label: const Text('Tháng này'),
            ),
      body: ContentWidth(maxWidth: _split ? Breakpoints.splitContent : Breakpoints.content, child: _body(cs)),
    );
  }

  Widget _body(ColorScheme cs) {
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error.toString(), textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: () {
                setState(() => _error = null);
                _init(context.read<AppState>());
              },
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Thử lại'),
            ),
          ],
        ),
      );
    }
    if (_scroll == null) return const Center(child: CircularProgressIndicator());

    // Chiều cao ô cố định: giới hạn cỡ chữ hệ thống để nội dung không tràn.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.1,
      child: Scrollbar(
        controller: _scroll,
        interactive: true,
        thickness: 8,
        radius: const Radius.circular(8),
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            for (final y in _years)
              SliverMainAxisGroup(
                slivers: [
                  SliverPersistentHeader(pinned: true, delegate: _YearHeader(y, _data[y], _split ? null : _actual, cs)),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: _goalH,
                      child: YearGoalCard(year: y),
                    ),
                  ),
                  SliverFixedExtentList(
                    itemExtent: _itemH,
                    delegate: SliverChildBuilderDelegate((context, i) {
                      final d = _data[y];
                      if (d == null) {
                        WidgetsBinding.instance.addPostFrameCallback((_) => _ensure(y));
                        return const _MonthPlaceholder();
                      }
                      void open() {
                        context.read<AppState>().setMonth(DateTime(y, i + 1));
                        // Thành viên (tab Kế hoạch): mở màn Giao dịch của tháng đó.
                        if (widget.embedded) {
                          Navigator.push(context, MaterialPageRoute(builder: (_) => const TransactionsScreen()));
                        } else {
                          Navigator.pop(context);
                        }
                      }

                      Widget card(bool actual, {EdgeInsets? padding}) => _MonthCard(
                        m: d['months'][i],
                        actual: actual,
                        isCurrent: _current == DateTime(y, i + 1),
                        onTap: open,
                        padding: padding,
                      );
                      if (!_split) return card(_actual);
                      return Row(
                        children: [
                          Expanded(child: card(false, padding: const EdgeInsets.fromLTRB(16, 6, 6, 6))),
                          Expanded(child: card(true, padding: const EdgeInsets.fromLTRB(6, 6, 16, 6))),
                        ],
                      );
                    }, childCount: 12),
                  ),
                ],
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                child: OutlinedButton.icon(
                  onPressed: _addYear,
                  icon: const Icon(Icons.add_rounded),
                  label: Text('Thêm năm ${_years.last + 1}'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tiêu đề năm (ghim khi cuộn): năm + Tổng tài sản cuối năm theo chế độ đang xem.
class _YearHeader extends SliverPersistentHeaderDelegate {
  _YearHeader(this.year, this.data, this.actual, this.cs);

  final int year;
  final Map? data;

  /// null: hiện cả kế hoạch và thực tế (2 cột song song).
  final bool? actual;
  final ColorScheme cs;

  @override
  double get minExtent => _PlanTimelineScreenState._headerH;
  @override
  double get maxExtent => _PlanTimelineScreenState._headerH;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    String? totalOf(bool actual) {
      if (data == null) return null;
      final months = List.from(data!['months']);
      // Thực tế: tháng gần nhất đã có số; kế hoạch: tháng 12.
      final last = actual ? months.lastWhere((m) => m['actual'] != null, orElse: () => null) : months.last;
      return last == null ? null : money(last[actual ? 'actual' : 'planned']['total_assets']);
    }

    String? total;
    if (actual != null) {
      final t = totalOf(actual!);
      if (t != null) total = 'Tổng TS ${actual! ? 'hiện có' : 'cuối năm'}: $t';
    } else {
      total = [
        if (totalOf(false) case final t?) 'Tổng TS cuối năm: $t',
        if (totalOf(true) case final t?) 'hiện có: $t',
      ].join(' · ');
      if (total.isEmpty) total = null;
    }
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          Text('Năm $year', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const Spacer(),
          if (total != null)
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  total,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cs.primary),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(_YearHeader old) => old.data != data || old.actual != actual || old.cs != cs;
}

class _MonthPlaceholder extends StatelessWidget {
  const _MonthPlaceholder();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
    child: Card(
      child: Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.outline),
        ),
      ),
    ),
  );
}

class _MonthCard extends StatelessWidget {
  const _MonthCard({required this.m, required this.actual, required this.isCurrent, required this.onTap, this.padding});

  final EdgeInsets? padding;
  final dynamic m;
  final bool actual;
  final bool isCurrent;
  final VoidCallback onTap;

  static const _loanColor = Color(0xFF7C3AED);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final planned = m['planned'];
    final act = m['actual'];
    final noActual = actual && act == null;
    final src = actual ? act : planned;
    final start = dateVn(m['start']).substring(0, 5);
    final end = dateVn(m['end']).substring(0, 5);
    final month = DateTime(m['year'] as int, m['month'] as int);
    final note = context.select<AppState, String?>((s) => s.noteOf(month));
    final member = context.select<AppState, bool>((s) => s.isMember);

    Widget row(String label, String key, Color? color, {bool bold = false, bool lowerIsBetter = false}) {
      final v = src?[key];
      double? diff;
      if (actual && act != null) diff = toNum(act[key]) - toNum(planned[key]);
      final good = diff == null || diff == 0 ? null : (diff > 0) != lowerIsBetter;
      return SizedBox(
        height: 22,
        child: Row(
          children: [
            Container(
              width: 4,
              height: 14,
              decoration: BoxDecoration(color: color ?? cs.outline, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            const Spacer(),
            if (good != null && diff!.abs() >= 1)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  '${diff > 0 ? '+' : '−'}${moneyShort(diff.abs())}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: good ? AppColors.income : AppColors.expense,
                  ),
                ),
              ),
            Text(
              v == null ? '—' : money(v),
              style: TextStyle(
                fontSize: bold ? 14 : 13,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                color: v != null && toNum(v) < 0 ? AppColors.expense : null,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: padding ?? const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Card(
        color: note != null
            ? Color.alphaBlend(noteColor.withValues(alpha: .08), Theme.of(context).cardTheme.color ?? cs.surface)
            : null,
        shape: isCurrent || note != null
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: isCurrent
                    ? const BorderSide(color: AppColors.income, width: 2)
                    : BorderSide(color: noteColor.withValues(alpha: .5)),
              )
            : null,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(
              children: [
                SizedBox(
                  height: 26,
                  child: Row(
                    children: [
                      Text(
                        'Tháng ${m['month']}/${m['year']}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: isCurrent ? AppColors.income : null,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('$start – $end', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                      const SizedBox(width: 4),
                      if (note != null || !member)
                        InkResponse(
                          radius: 16,
                          onTap: () => showMonthNote(context, month),
                          child: Tooltip(
                            message: note ?? 'Thêm ghi chú tháng',
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: Icon(
                                note != null ? Icons.sticky_note_2_rounded : Icons.sticky_note_2_outlined,
                                size: 17,
                                color: note != null ? noteColor : cs.outlineVariant,
                              ),
                            ),
                          ),
                        ),
                      if (note != null)
                        Expanded(
                          child: Text(
                            note,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, color: noteColor, fontWeight: FontWeight.w600),
                          ),
                        )
                      else
                        const Spacer(),
                      if (isCurrent)
                        _Badge('Hiện tại', AppColors.income)
                      else if (noActual)
                        _Badge('Chưa diễn ra', cs.outline),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                row('Thu', 'income', AppColors.income),
                row('Chi (gồm thẻ)', 'expense', AppColors.expense, lowerIsBetter: true),
                row('Vay', 'loan', _loanColor, lowerIsBetter: true),
                row('Tích lũy trong tháng', 'saving', AppColors.warning.withValues(alpha: .55)),
                const Padding(padding: EdgeInsets.symmetric(vertical: 4), child: Divider()),
                row('Còn lại', 'remaining', cs.primary),
                row('Tích lũy', 'accumulation', AppColors.warning),
                row('Tổng tài sản', 'total_assets', cs.onSurface, bold: true),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
    child: Text(
      text,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
    ),
  );
}
