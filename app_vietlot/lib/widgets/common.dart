import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/games.dart';
import '../logic/analyzer.dart';
import '../state/app_state.dart';
import 'glass.dart';

/// Cung cấp AppState cho cây widget; widget gọi [AppScope.of] sẽ tự rebuild khi state đổi.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/// Màu nhiệt: 0 = lạnh (xanh) → 1 = nóng (đỏ).
Color heatColor(double t) {
  t = t.clamp(0.0, 1.0);
  return t < .5
      ? Color.lerp(AppColors.cold, const Color(0xFFAF52DE), t * 2)!
      : Color.lerp(const Color(0xFFAF52DE), AppColors.hot, (t - .5) * 2)!;
}

/// Quả bóng số kiểu xổ số.
class Ball extends StatelessWidget {
  const Ball(this.n, {super.key, this.color, this.size = 38, this.special = false, this.outlined = false, this.onTap});

  final int n;
  final Color? color;
  final double size;
  final bool special;
  final bool outlined;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = color ?? (special ? AppColors.warning : Theme.of(context).colorScheme.primary);
    final ball = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: outlined
            ? null
            : RadialGradient(
                center: const Alignment(-.35, -.4),
                radius: .95,
                colors: [Color.lerp(c, Colors.white, .35)!, c, Color.lerp(c, Colors.black, .18)!],
                stops: const [0, .55, 1],
              ),
        color: outlined ? c.withValues(alpha: .12) : null,
        border: outlined ? Border.all(color: c.withValues(alpha: .5), width: 1.2) : null,
        boxShadow: outlined
            ? null
            : [BoxShadow(color: c.withValues(alpha: .35), blurRadius: 6, offset: const Offset(0, 2))],
      ),
      child: Text(
        two(n),
        style: TextStyle(
          color: outlined ? c : Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: size * .4,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    if (onTap == null) return ball;
    return GestureDetector(onTap: onTap, child: ball);
  }
}

/// Một hàng bóng số (+ số đặc biệt nếu có).
class BallRow extends StatelessWidget {
  const BallRow({super.key, required this.numbers, this.special, this.size = 38, this.highlight, this.color});

  final List<int> numbers;
  final int? special;
  final double size;

  /// Nếu có: chỉ tô đậm các số thuộc tập này, các số khác hiển thị viền.
  final Set<int>? highlight;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final n in numbers) Ball(n, size: size, color: color, outlined: highlight != null && !highlight!.contains(n)),
        if (special != null) ...[
          Container(width: 1, height: size * .7, color: Theme.of(context).dividerColor),
          Ball(special!, size: size, special: true),
        ],
      ],
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(fontSize: 20, letterSpacing: -.4, color: cs.onSurface, fontWeight: FontWeight.w700),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.child, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Card(child: Padding(padding: padding, child: child)),
    );
  }
}

/// Thanh ngang thể hiện tỉ lệ.
class Bar extends StatelessWidget {
  const Bar({super.key, required this.value, required this.color, this.height = 8});
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: color.withValues(alpha: .14)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value.clamp(0.0, 1.0),
              child: ColoredBox(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tiêu đề lớn của tab + bộ chọn loại hình xổ số.
class GameHeader extends StatelessWidget {
  const GameHeader({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final data = s.data;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontSize: 34, fontWeight: FontWeight.w800),
                ),
              ),
              Glass(
                shape: BoxShape.circle,
                shadow: false,
                child: s.loading
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
                      )
                    : IconButton(
                        tooltip: 'Tải lại dữ liệu',
                        onPressed: () => s.refresh(force: true),
                        icon: const Icon(Icons.refresh_rounded),
                      ),
              ),
            ],
          ),
          if (data != null)
            Text(
              'Dữ liệu ${s.draws.length} kỳ · cập nhật ${fmtAgo(data.fetchedAt)}',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
            ),
          const SizedBox(height: 14),
          Padding(padding: const EdgeInsets.only(right: 8), child: GamePicker(value: s.gameId, onChanged: s.setGame)),
        ],
      ),
    );
  }
}

/// Bộ chọn loại hình dạng viên thuốc: mục đang chọn tô gradient màu loại hình.
class GamePicker extends StatelessWidget {
  const GamePicker({super.key, required this.value, required this.onChanged});
  final GameId value;
  final ValueChanged<GameId> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Glass(
      borderRadius: BorderRadius.circular(22),
      padding: const EdgeInsets.all(4),
      shadow: false,
      child: Row(
        children: [
          for (final g in Game.all)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(g.id),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: g.id == value
                        ? LinearGradient(colors: [Color.lerp(g.color, Colors.white, .12)!, Color.lerp(g.color, Colors.black, .2)!])
                        : null,
                    boxShadow: g.id == value
                        ? [BoxShadow(color: g.color.withValues(alpha: .4), blurRadius: 12, offset: const Offset(0, 4))]
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (g.id != value) ...[
                        Container(width: 7, height: 7, decoration: BoxDecoration(color: g.color, shape: BoxShape.circle)),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        g.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: g.id == value ? Colors.white : cs.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Khung chuẩn cho một tab: tiêu đề lớn, thanh tiêu đề kính hiện ra khi cuộn, kéo để tải lại, trạng thái tải/lỗi/rỗng.
class TabPage extends StatefulWidget {
  const TabPage({super.key, required this.title, required this.builder});
  final String title;
  final List<Widget> Function(BuildContext context, Analysis a) builder;

  @override
  State<TabPage> createState() => _TabPageState();
}

class _TabPageState extends State<TabPage> {
  bool _scrolled = false;

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    final v = n.metrics.pixels > 56;
    if (v != _scrolled) setState(() => _scrolled = v);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final a = s.analysis;
    final cs = Theme.of(context).colorScheme;
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: RefreshIndicator(
            edgeOffset: top,
            onRefresh: () => s.refresh(force: true),
            child: ListView(
              padding: EdgeInsets.only(top: top, bottom: kTabBarSpace),
              children: [
                GameHeader(title: widget.title),
                if (s.error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Card(
                      color: cs.error.withValues(alpha: .1),
                      child: ListTile(
                        leading: Icon(Icons.wifi_off_rounded, color: cs.error),
                        title: Text(s.error!, style: TextStyle(color: cs.error, fontSize: 14)),
                        trailing: TextButton(onPressed: () => s.refresh(force: true), child: const Text('Thử lại')),
                      ),
                    ),
                  ),
                if (a == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 120),
                    child: Center(
                      child: s.loading
                          ? const Column(
                              children: [
                                CircularProgressIndicator(),
                                SizedBox(height: 16),
                                Text('Đang tải kết quả các kỳ quay…'),
                              ],
                            )
                          : Text('Chưa có dữ liệu', style: TextStyle(color: cs.onSurfaceVariant)),
                    ),
                  )
                else
                  ...widget.builder(context, a),
              ],
            ),
          ),
        ),
        // Thanh tiêu đề thu gọn.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            ignoring: !_scrolled,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: _scrolled ? 1 : 0,
              child: Glass(
                borderRadius: BorderRadius.zero,
                shadow: false,
                child: Padding(
                  padding: EdgeInsets.only(top: top),
                  child: SizedBox(
                    height: 46,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: s.game.color.withValues(alpha: .15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            s.game.name,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: s.game.color),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Nền "ambient": các quầng màu mờ pha màu loại hình đang chọn, nằm sau mọi tab.
class AmbientBackground extends StatelessWidget {
  const AmbientBackground({super.key, required this.color, required this.child});
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color),
      duration: const Duration(milliseconds: 600),
      builder: (context, c, _) {
        final tint = c ?? color;
        final hsl = HSLColor.fromColor(tint);
        final second = hsl.withHue((hsl.hue + 40) % 360).toColor();
        final third = hsl.withHue((hsl.hue + 300) % 360).toColor();
        Widget blob(Alignment at, Color col, double a) => Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: at,
                radius: .9,
                colors: [col.withValues(alpha: dark ? a * .55 : a), col.withValues(alpha: 0)],
              ),
            ),
          ),
        );
        return Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: bg)),
            blob(const Alignment(-1.1, -1.05), tint, .30),
            blob(const Alignment(1.2, -.55), second, .20),
            blob(const Alignment(-.6, 1.1), third, .14),
            Positioned.fill(child: child),
          ],
        );
      },
      child: child,
    );
  }
}

class Disclaimer extends StatelessWidget {
  const Disclaimer({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Mỗi kỳ quay Vietlott là ngẫu nhiên và độc lập: kết quả các kỳ trước không làm thay đổi xác suất kỳ sau. '
              'Các con số ở đây chỉ là thống kê lịch sử để tham khảo, không đảm bảo trúng thưởng. Hãy chơi có trách nhiệm.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bảng chi tiết một con số.
void showNumberSheet(BuildContext context, Analysis a, int n) {
  final st = a.stats[n - 1];
  final g = a.game;
  final expected = a.window.length * g.pNumber;
  final rank = a.ranked.indexWhere((e) => e.n == n) + 1;
  final partners = [for (var m = 1; m <= g.maxNumber; m++) if (m != n) (m, a.pairCount(n, m))]
    ..sort((x, y) => y.$2.compareTo(x.$2));
  final lastDraw = a.history.lastWhere((d) => d.main.contains(n), orElse: () => a.history.first);
  final everSeen = lastDraw.main.contains(n);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      Widget row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(child: Text(k, style: TextStyle(color: cs.onSurfaceVariant))),
            Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Ball(n, size: 56, color: heatColor(st.score)),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Số ${two(n)}', style: Theme.of(ctx).textTheme.titleLarge),
                        Text(
                          'Hạng $rank/${g.maxNumber} · điểm ${pct(st.score)} '
                          '(${a.strategy.label})',
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              row('Số lần về (${a.window.length} kỳ)', '${st.freq} lần · kỳ vọng ${expected.toStringAsFixed(1)}'),
              row('Độ lệch so với ngẫu nhiên', '${st.z >= 0 ? '+' : ''}${st.z.toStringAsFixed(2)}σ'),
              row('Số kỳ chưa về', '${st.gap} kỳ'),
              row('Gan dài nhất trong cửa sổ', '${st.maxGap} kỳ'),
              if (everSeen) row('Lần về gần nhất', '${fmtDrawId(lastDraw.id)} · ${fmtDate(lastDraw.date)}'),
              const SizedBox(height: 8),
              Text('Hay về cùng', style: TextStyle(color: cs.onSurfaceVariant)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in partners.take(6))
                    Column(
                      children: [
                        Ball(p.$1, size: 34, outlined: true),
                        Text('${p.$2}×', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
