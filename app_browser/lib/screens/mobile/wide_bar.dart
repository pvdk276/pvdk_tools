import 'package:flutter/material.dart';

import '../../browser/bookmarks.dart';
import '../../browser/private_mode.dart';
import '../../browser/tabs.dart';
import '../../browser/web_tab.dart';
import '../../core/native.dart';
import '../../core/urls.dart';
import '../../widgets/common.dart';
import '../../widgets/glass.dart';

/// Máy tính bảng, máy tính: đủ rộng cho dải tab và thanh địa chỉ ở trên. Điện thoại xoay ngang vẫn dùng thanh dưới.
/// Windows, macOS: chỉ xét bề ngang vì cửa sổ thường thấp.
bool isBigScreen(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return (Native.isDesktop ? size.width : size.shortestSide) >= 600;
}

const _tabHeight = 40.0;
const _toolHeight = 48.0;
const _margin = 8.0;

/// Chiều cao [WideBar], chưa tính thanh trạng thái.
const wideBarHeight = _tabHeight + _toolHeight + _margin * 2;

/// Thanh trên cùng cho màn hình lớn: dải tab, nút điều hướng và ô địa chỉ.
class WideBar extends StatelessWidget {
  const WideBar(this.tab, {super.key, required this.onSearch, required this.onMenu});

  final WebTab tab;
  final VoidCallback onSearch;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(_margin),
    child: SizedBox(
      height: _tabHeight + _toolHeight,
      child: Glass(
        borderRadius: BorderRadius.circular(22),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              const SizedBox(height: _tabHeight, child: _TabStrip()),
              Expanded(child: _tools(context)),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _tools(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bookmarks = tab.private ? Bookmarks.private : Bookmarks.instance;
    Widget button(IconData icon, String tooltip, VoidCallback? onPressed) =>
        IconButton(tooltip: tooltip, icon: Icon(icon, size: 21), color: cs.onSurface, onPressed: onPressed);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          button(Icons.arrow_back_rounded, 'Quay lại', tab.home ? null : tab.back),
          button(Icons.arrow_forward_rounded, 'Tiến tới', !tab.home && tab.canForward ? tab.forward : null),
          button(Icons.refresh_rounded, 'Tải lại', tab.home ? null : tab.reload),
          button(Icons.home_rounded, 'Trang bắt đầu', tab.home ? null : tab.goHome),
          const SizedBox(width: 6),
          Expanded(child: _address(cs)),
          const SizedBox(width: 6),
          if (!tab.home) ...[
            ListenableBuilder(
              listenable: bookmarks,
              builder: (context, _) {
                final saved = bookmarks.has(tab.url);
                return button(
                  saved ? Icons.star_rounded : Icons.star_border_rounded,
                  saved ? 'Bỏ yêu thích' : 'Thêm yêu thích',
                  () => bookmarks.toggle(tab.url, tab.title),
                );
              },
            ),
            if (!Native.isDesktop)
              button(
                tab.desktop ? Icons.smartphone_rounded : Icons.desktop_windows_rounded,
                tab.desktop ? 'Bản di động' : 'Bản máy tính',
                () => tab.setDesktop(!tab.desktop),
              ),
          ],
          button(Icons.more_horiz_rounded, 'Thêm', onMenu),
        ],
      ),
    );
  }

  Widget _address(ColorScheme cs) => Material(
    color: cs.onSurface.withValues(alpha: .08),
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onSearch,
      child: SizedBox(
        height: 36,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Icon(
                    tab.private
                        ? Icons.visibility_off_rounded
                        : tab.home
                        ? Icons.search_rounded
                        : tab.url.startsWith('https')
                        ? Icons.lock_rounded
                        : Icons.lock_open_rounded,
                    size: 16,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tab.home ? 'Tìm hoặc nhập địa chỉ' : hostOf(tab.url),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: tab.home ? cs.onSurfaceVariant : cs.onSurface, fontSize: 15),
                    ),
                  ),
                ],
              ),
            ),
            if (tab.loading && !tab.home)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: LinearProgressIndicator(
                  value: tab.progress == 0 ? null : tab.progress / 100,
                  minHeight: 2.5,
                  backgroundColor: Colors.transparent,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _TabStrip extends StatefulWidget {
  const _TabStrip();

  @override
  State<_TabStrip> createState() => _TabStripState();
}

class _TabStripState extends State<_TabStrip> {
  final _scroll = ScrollController();
  WebTab? _shown;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Đổi tab thì cuộn dải để thấy tab đang xem.
  void _reveal(WebTab current, int index, double width) {
    if (_shown == current) return;
    _shown = current;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final p = _scroll.position;
      final start = index * width;
      final to = p.pixels.clamp(start + width - p.viewportDimension, start).clamp(0.0, p.maxScrollExtent);
      if (to != p.pixels) {
        _scroll.animateTo(to, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Tabs.instance, PrivateMode.instance]),
    builder: (context, _) {
      final tabs = Tabs.instance.tabs;
      final current = Tabs.instance.current;
      return LayoutBuilder(
        builder: (context, box) {
          const add = 44.0;
          // Rộng tối thiểu 120: màn hình hẹp nhất vẫn chứa đủ một tab.
          final width = ((box.maxWidth - add - 6) / tabs.length).clamp(120.0, 230.0);
          _reveal(current, tabs.indexOf(current), width);
          return Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Row(
              children: [
                Flexible(
                  child: SizedBox(
                    width: width * tabs.length,
                    child: ListView.builder(
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.zero,
                      itemExtent: width,
                      itemCount: tabs.length,
                      itemBuilder: (context, i) => ListenableBuilder(
                        key: ValueKey(tabs[i].id),
                        listenable: tabs[i],
                        builder: (context, _) => _tab(context, tabs[i], tabs[i] == current),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: add,
                  child: IconButton(
                    tooltip: 'Tab mới',
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.add_rounded, size: 21),
                    color: Theme.of(context).colorScheme.onSurface,
                    onPressed: Tabs.instance.open,
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );

  Widget _tab(BuildContext context, WebTab t, bool selected) {
    final cs = Theme.of(context).colorScheme;
    // Chưa nhập mã khóa thì không lộ tên trang của tab riêng tư.
    final label = t.private && (t.home || PrivateMode.instance.locked) ? 'Tab riêng tư' : t.label;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 2),
      child: Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 600),
        child: Material(
          color: selected ? cs.onSurface.withValues(alpha: .12) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: GestureDetector(
            // Chuột giữa: đóng tab.
            onTertiaryTapUp: (_) => Tabs.instance.close(t),
            child: InkWell(
              onTap: () => Tabs.instance.select(t),
              child: Row(
                children: [
                  const SizedBox(width: 9),
                  t.private
                      ? Icon(Icons.visibility_off_rounded, size: 17, color: cs.onSurfaceVariant)
                      : t.home
                      ? Icon(Icons.home_rounded, size: 17, color: cs.onSurfaceVariant)
                      : SiteIcon(t.url, size: 17),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        color: selected ? cs.onSurface : cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: 'Đóng tab',
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Tabs.instance.close(t),
                      child: SizedBox(
                        width: 32,
                        height: 32,
                        child: Icon(Icons.close_rounded, size: 15, color: cs.onSurfaceVariant),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
