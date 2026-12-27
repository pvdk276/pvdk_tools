import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../browser/bookmarks.dart';
import '../../browser/home_widget.dart';
import '../../browser/private_mode.dart';
import '../../browser/spaces.dart';
import '../../browser/tabs.dart';
import '../../browser/web_tab.dart';
import '../../chat/chat_service.dart';
import '../../core/account.dart';
import '../../core/native.dart';
import '../../core/theme.dart';
import '../../core/urls.dart';
import '../../remote/remote_client.dart';
import '../../widgets/common.dart';
import '../../widgets/fullscreen.dart';
import '../../widgets/glass.dart';
import '../../widgets/home_backdrop.dart';
import 'address_bar.dart';
import 'chat_screen.dart';
import 'crop_screen.dart';
import 'library_screen.dart';
import 'passwords_screen.dart';
import 'private_screen.dart';
import 'remote_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'share_screen.dart';
import 'spaces_screen.dart';
import 'tabs_screen.dart';
import 'wide_bar.dart';
import 'widget_panel.dart';
import 'widgets_screen.dart';

/// Màn hình chính trên điện thoại: thanh công cụ kính ở dưới (thu gọn khi cuộn đọc), trang web nằm trọn phía trên
/// thanh để nút hay menu ở đáy trang không bị che; vùng quanh thanh tô theo màu đáy trang nên nhìn liền một khối.
/// Máy tính bảng, máy tính: dải tab và thanh địa chỉ ở trên cùng (wide_bar.dart).
class BrowserScreen extends StatelessWidget {
  const BrowserScreen({super.key});

  @override
  Widget build(BuildContext context) => MediaQuery.removePadding(
    context: context,
    // Máy tính: dải tab nằm ngay trong hàng nút cửa sổ nên không chừa hàng đó.
    removeTop: Native.isDesktop && isBigScreen(context),
    child: _browser(),
  );

  Widget _browser() => ListenableBuilder(
    listenable: Tabs.instance,
    builder: (context, _) {
      final tab = Tabs.instance.current;
      return ListenableBuilder(
        listenable: tab,
        builder: (context, _) => PopScope(
          canPop: tab.home && !tab.private,
          onPopInvokedWithResult: (popped, _) {
            if (popped) return;
            if (tab.private && (tab.home || PrivateMode.instance.locked)) {
              Tabs.instance.leavePrivate();
            } else {
              unawaited(tab.back());
            }
          },
          child: tab.private
              ? PrivateGate(onLeave: Tabs.instance.leavePrivate, builder: (_) => _Page(tab))
              : _Page(tab),
        ),
      );
    },
  );
}

const _barHeight = 50.0;
const _miniHeight = 28.0;

/// Khoảng cách tối thiểu từ thanh công cụ tới mép dưới màn hình.
const _barBottom = 10.0;

class _Page extends StatelessWidget {
  const _Page(this.tab);

  final WebTab tab;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final wide = isBigScreen(context);
    final mini = tab.reading && !tab.home && tab.error == null;
    final miniTop = mini && wide;
    final topBar = miniTop ? miniWideBarHeight : wideBarHeight;
    final wideBar = SafeArea(
      bottom: false,
      child: miniTop ? MiniWideBar(tab) : WideBar(tab, onMenu: () => _showMenu(context, tab)),
    );
    // Windows, video toàn màn hình: chỉ ẩn thanh công cụ, giữ nguyên khung trang để video không gián đoạn.
    final bars = !tab.immersive;
    final covered = typing || !bars
        ? 0.0
        : wide
        ? MediaQuery.paddingOf(context).bottom
        : max(MediaQuery.paddingOf(context).bottom, _barBottom) + (mini ? _miniHeight + 4 : _barHeight + 8);
    final color = tab.home || tab.error != null ? null : tab.pageColor;
    final theme = Theme.of(context);
    // Thanh sáng / tối theo trang web, không theo máy: chữ luôn đọc được trên màu của trang.
    final brightness = color == null ? theme.brightness : ThemeData.estimateBrightnessForColor(color);
    final page = Scaffold(
      backgroundColor: cs.surface,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (tab.home)
            // Builder: lấy thông số bên trong Scaffold, nơi bàn phím đã được trừ ra.
            Builder(
              builder: (context) => MediaQuery(
                data: _belowBar(context, wide),
                child: tab.private ? PrivateHome(tab) : _StartPage(tab.space),
              ),
            )
          else
            SafeArea(
              bottom: false,
              child: Padding(
                padding: EdgeInsets.only(top: wide && bars ? topBar : 0, bottom: covered),
                child: tab.error == null
                    ? WebViewWidget(key: ValueKey(tab.id), controller: tab.controller)
                    : _ErrorView(tab),
              ),
            ),
          if (color != null && !typing)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedContainer(duration: const Duration(milliseconds: 220), height: covered, color: color),
            ),
          if (wide && bars)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: !tab.private
                  ? BackdropBar(
                      space: tab.space,
                      height: MediaQuery.paddingOf(context).top + topBar,
                      // Máy tính bảng: bàn phím ảo làm trang bắt đầu thấp lại, nền của thanh phải theo cho liền.
                      keyboard: tab.home ? MediaQuery.viewInsetsOf(context).bottom : 0,
                      builder: (_) => wideBar,
                    )
                  : wideBar,
            )
          else if (!typing && bars)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                minimum: const EdgeInsets.only(bottom: _barBottom),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      layoutBuilder: (current, previous) =>
                          Stack(alignment: Alignment.bottomCenter, children: [...previous, ?current]),
                      child: Theme(
                        key: ValueKey(mini),
                        data: brightness == theme.brightness
                            ? theme
                            : buildTheme(brightness, seed: Spaces.instance.current.tint),
                        child: mini ? _MiniBar(tab) : _BottomBar(tab),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    // Trang web vẫn nằm bên dưới video toàn màn hình: gỡ WebView ra sẽ làm video dừng.
    return Stack(
      fit: StackFit.expand,
      children: [
        page,
        if (tab.fullscreen != null) FullscreenVideo(child: tab.fullscreen!),
      ],
    );
  }
}

/// Nền trang bắt đầu vẫn phủ kín màn hình, chỉ nội dung lùi xuống dưới thanh trên cùng.
MediaQueryData _belowBar(BuildContext context, bool wide) {
  final mq = MediaQuery.of(context);
  if (!wide) return mq;
  return mq.copyWith(padding: mq.padding.copyWith(top: mq.padding.top + wideBarHeight));
}

Future<void> _search(BuildContext context, WebTab tab) async {
  if (AddressBar.edit case final edit?) return edit();
  final url = await openSearch(context, initial: tab.home ? '' : tab.url, private: tab.private);
  if (url != null) await tab.load(url);
}

class _BottomBar extends StatelessWidget {
  const _BottomBar(this.tab);

  final WebTab tab;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final count = Tabs.instance.tabs.length;
    return Padding(
      key: const ValueKey('bar'),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          GlassIconButton(
            size: 50,
            icon: Icons.arrow_back_ios_new_rounded,
            tooltip: 'Quay lại',
            iconColor: tab.home ? cs.outline.withValues(alpha: .5) : cs.onSurface,
            onPressed: tab.home ? null : tab.back,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Glass(
              borderRadius: BorderRadius.circular(25),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => _search(context, tab),
                  child: SizedBox(
                    height: 50,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Row(
                          children: [
                            const SizedBox(width: 14),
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
                                style: TextStyle(color: tab.home ? cs.onSurfaceVariant : cs.onSurface, fontSize: 16),
                              ),
                            ),
                            if (!tab.home)
                              IconButton(
                                tooltip: 'Tải lại',
                                icon: const Icon(Icons.refresh_rounded, size: 20),
                                onPressed: tab.reload,
                              ),
                          ],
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
              ),
            ),
          ),
          const SizedBox(width: 8),
          Glass(
            borderRadius: BorderRadius.circular(25),
            child: Material(
              type: MaterialType.transparency,
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Tab',
                    constraints: const BoxConstraints.tightFor(width: 46, height: 50),
                    icon: Container(
                      width: 23,
                      height: 23,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: Spaces.instance.current.isGeneral ? cs.onSurface : cs.primary,
                          width: 1.8,
                        ),
                      ),
                      child: Text(
                        count > 99 ? '∞' : '$count',
                        style: TextStyle(fontSize: 11, height: 1, fontWeight: FontWeight.w700, color: cs.onSurface),
                      ),
                    ),
                    onPressed: () =>
                        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const TabsScreen())),
                  ),
                  IconButton(
                    tooltip: 'Thêm',
                    constraints: const BoxConstraints.tightFor(width: 46, height: 50),
                    icon: Icon(Icons.more_horiz_rounded, color: cs.onSurface),
                    onPressed: () => _showMenu(context, tab),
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

/// Thanh thu gọn khi đang đọc: chỉ còn tên miền, chạm để mở lại.
class _MiniBar extends StatelessWidget {
  const _MiniBar(this.tab);

  final WebTab tab;

  @override
  Widget build(BuildContext context) => Glass(
    key: const ValueKey('mini'),
    borderRadius: BorderRadius.circular(_miniHeight / 2),
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => _search(context, tab),
        child: SizedBox(
          height: _miniHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Center(
              widthFactor: 1,
              child: Text(
                hostOf(tab.url),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void _showMenu(BuildContext context, WebTab tab) {
  void push(Widget page) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      settings: page is BookmarksScreen && page.private ? const RouteSettings(name: PrivateMode.route) : null,
      builder: (_) => page,
    ),
  );

  final page = !tab.home;
  final bookmarks = Bookmarks.forTab(private: tab.private, space: tab.space);
  final saved = bookmarks.has(tab.url);
  final space = Spaces.instance.current;
  final unread = ChatService.instance.unread;
  final wide = isBigScreen(context);
  final window = Native.privateWindow;
  // Màn hình lớn đã có sẵn nút yêu thích, tiến tới, trang bắt đầu, bản máy tính và space ở thanh trên cùng.
  final groups = <(String, List<(IconData, String, VoidCallback)>)>[
    if (page)
      (
        'Trang này',
        [
          if (!wide)
            (
              saved ? Icons.star_rounded : Icons.star_border_rounded,
              saved ? 'Bỏ yêu thích' : 'Thêm yêu thích',
              () async {
                await bookmarks.toggle(tab.url, tab.title);
                final list = tab.private ? 'Yêu thích riêng tư' : 'Yêu thích';
                toast(saved ? 'Đã bỏ khỏi $list' : 'Đã thêm vào $list');
              },
            ),
          (
            Icons.copy_rounded,
            'Chép liên kết',
            () async {
              await Clipboard.setData(ClipboardData(text: tab.url));
              toast('Đã chép liên kết');
            },
          ),
          if (!window) (Icons.cast_rounded, 'Gửi lên TV', () => sendToTv(context, tab.url)),
          if (!wide) ...[
            if (!Native.isDesktop)
              (
                tab.desktop ? Icons.smartphone_rounded : Icons.desktop_windows_rounded,
                tab.desktop ? 'Bản di động' : 'Bản máy tính',
                () => tab.setDesktop(!tab.desktop),
              ),
            (Icons.arrow_forward_rounded, 'Tiến tới', tab.forward),
            (Icons.home_rounded, 'Trang bắt đầu', tab.goHome),
          ],
        ],
      ),
    (
      'Duyệt web',
      [
        if (Spaces.enabled && !wide) (space.iconData, 'Space: ${space.name}', () => openSpaces(context)),
        (Icons.bookmarks_rounded, 'Yêu thích', () => push(BookmarksScreen(private: tab.private))),
        if (!window) (Icons.history_rounded, 'Lịch sử', () => push(const LibraryScreen())),
        if (page || !tab.private) (Icons.key_rounded, 'Mật khẩu', () => pickPassword(context, tab)),
      ],
    ),
    // Cửa sổ riêng tư chỉ để duyệt web; những việc này làm ở cửa sổ chính.
    if (!window)
      (
        'Kết nối',
        [
          (Icons.forum_rounded, unread > 0 ? 'Tin nhắn ($unread)' : 'Tin nhắn', () => push(const ThreadsScreen())),
          (Icons.settings_remote_rounded, 'Điều khiển TV', () => push(const RemoteScreen())),
          (Icons.send_rounded, 'Gửi tệp', () => push(const ShareScreen())),
        ],
      ),
    if (Native.hasPrivate)
      (
        'Riêng tư',
        [
          (
            Icons.visibility_off_rounded,
            Native.isDesktop && !window ? 'Cửa sổ riêng tư' : 'Tab riêng tư',
            openPrivateTab,
          ),
          (Icons.folder_special_rounded, 'Tệp riêng tư', () => push(const PrivateFilesScreen())),
          if (tab.private && !window) ...[
            (Icons.tab_rounded, 'Về tab thường', Tabs.instance.leavePrivate),
            (Icons.delete_sweep_rounded, 'Đóng riêng tư', Tabs.instance.closePrivate),
          ],
        ],
      ),
  ];
  final (lastIcon, lastLabel, lastAction) = window
      ? (Icons.close_rounded, 'Đóng cửa sổ', Tabs.instance.leavePrivate)
      : (Icons.settings_rounded, 'Cài đặt', () => push(const SettingsScreen()));
  Widget panel(BuildContext c) => Glass(
    borderRadius: BorderRadius.circular(34),
    // Máy tính: mờ hơn và đậm hơn. macOS không làm mờ được trang web phía sau nên lớp màu phải gần như đặc.
    blur: Native.isDesktop ? 60 : 22,
    opacity: Platform.isMacOS
        ? .98
        : Native.isDesktop
        ? .9
        : null,
    padding: const EdgeInsets.fromLTRB(12, 20, 12, 10),
    // Bên trong lớp kính, để màu khi rê chuột và bấm không bị kính che.
    child: Material(
      type: MaterialType.transparency,
      child: ListView(
        shrinkWrap: true,
        children: [
          if (page)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
              child: Row(
                children: [
                  SiteIcon(tab.url, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tab.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(c).textTheme.titleMedium,
                        ),
                        Text(hostOf(tab.url), style: TextStyle(color: Theme.of(c).colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          for (final (title, items) in groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(c).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            LayoutBuilder(
              builder: (c, box) => Wrap(
                children: [
                  for (final (icon, label, action) in items)
                    SizedBox(
                      width: box.maxWidth / 4,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () {
                          Navigator.pop(c);
                          action();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 3),
                          child: Column(
                            children: [
                              Icon(icon, size: 25, color: Theme.of(c).colorScheme.primary),
                              const SizedBox(height: 6),
                              Text(
                                label,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 12, height: 1.25),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(indent: 12, endIndent: 12, height: 17),
          ],
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            leading: Icon(lastIcon),
            title: Text(lastLabel),
            onTap: () {
              Navigator.pop(c);
              lastAction();
            },
          ),
        ],
      ),
    ),
  );
  final settings = tab.private ? const RouteSettings(name: PrivateMode.route) : null;
  if (wide) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black12,
      routeSettings: settings,
      builder: (c) => SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, wideBarHeight, 12, 12),
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: panel(c)),
          ),
        ),
      ),
    );
    return;
  }
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    showDragHandle: false,
    isScrollControlled: true,
    routeSettings: settings,
    builder: (c) => SafeArea(minimum: const EdgeInsets.all(12), child: panel(c)),
  );
}

class _ErrorView extends StatelessWidget {
  const _ErrorView(this.tab);

  final WebTab tab;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off_rounded, size: 56, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 16),
          Text(
            'Không mở được ${hostOf(tab.url)}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            tab.error!,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: tab.reload, child: const Text('Thử lại')),
        ],
      ),
    ),
  );
}

/// Thẻ nhỏ mở nhanh một chức năng ở trang bắt đầu.
class _HomeCard extends StatelessWidget {
  const _HomeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Glass(
      borderRadius: BorderRadius.circular(20),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Badge(
                  isLabelVisible: badge > 0,
                  label: Text(badge > 99 ? '99+' : '$badge'),
                  child: Icon(icon, size: 24, color: cs.primary),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StartPage extends StatelessWidget {
  const _StartPage(this.space);

  final String space;

  @override
  Widget build(BuildContext context) => HomeBackdrop(
    space: space,
    builder: (context) => SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          Spaces.instance,
          Bookmarks.instance,
          Bookmarks.of(space),
          History.of(space),
          Account.instance,
          RemoteClient.instance,
          ChatService.instance,
          HomeWidgets.instance,
        ]),
        builder: (context, _) {
          final tt = Theme.of(context).textTheme;
          final cs = Theme.of(context).colorScheme;
          final name = Account.instance.name ?? '';
          final remote = RemoteClient.instance;
          final screen = MediaQuery.sizeOf(context);
          // Máy tính bảng: widget bên trái, yêu thích và lịch sử bên phải. Điện thoại xoay ngang quá thấp nên giữ một cột.
          final wide = screen.width >= 840 && screen.height >= 480;
          final here = Spaces.instance.find(space) ?? Space.general;
          final bookmarks = Bookmarks.of(space);
          final recent = History.of(space).items.take(wide ? 12 : 5).toList();
          final unread = ChatService.instance.unread;
          final item = HomeWidgets.instance.of(space);
          void push(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
          final main = Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 120),
                children: [
                  Row(
                    children: [
                      if (!here.isGeneral) ...[SpaceIcon(here, size: 40), const SizedBox(width: 12)],
                      Expanded(
                        child: Text(
                          here.isGeneral ? (name.isEmpty ? 'Xin chào' : 'Chào $name') : here.name,
                          maxLines: here.isGeneral ? null : 1,
                          overflow: here.isGeneral ? null : TextOverflow.ellipsis,
                          style: tt.headlineLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Widget',
                        icon: Icon(Icons.widgets_rounded, color: cs.onSurface),
                        onPressed: () => push(const WidgetsScreen()),
                      ),
                      IconButton(
                        tooltip: 'Ảnh nền',
                        icon: Icon(Icons.wallpaper_rounded, color: cs.onSurface),
                        onPressed: () => editBackground(context, space),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: _HomeCard(
                          icon: Icons.settings_remote_rounded,
                          title: 'Điều khiển TV',
                          subtitle: remote.connected ? remote.device?.name ?? 'Đã kết nối' : 'Trackpad, bàn phím',
                          onTap: () => push(const RemoteScreen()),
                        ),
                      ),
                      // Màn hình lớn đã có khung widget ở cột trái.
                      if (!wide && item.kind != WidgetKind.off) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: item.url == null
                              ? _HomeCard(
                                  icon: item.icon,
                                  title: item.label,
                                  subtitle: unread > 0 ? '$unread tin chưa đọc' : 'Cả nhà',
                                  badge: unread,
                                  onTap: () => push(const ThreadsScreen()),
                                )
                              : _HomeCard(
                                  icon: item.icon,
                                  title: item.label,
                                  subtitle: item.kind == WidgetKind.ai ? 'Trợ lý AI' : 'Mở trang',
                                  onTap: () => Tabs.instance.current.load(item.url!),
                                ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 28),
                  Text('Yêu thích', style: tt.titleLarge),
                  const SizedBox(height: 14),
                  if (bookmarks.shown.isEmpty)
                    Text(
                      'Chưa có trang nào trong space này. Khi đang xem một trang, mở menu ⋯ và chọn "Thêm yêu thích".',
                      style: TextStyle(color: cs.onSurfaceVariant),
                    )
                  else
                    _grid(context, bookmarks),
                  if (!here.isGeneral && Bookmarks.instance.items.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Space Chung', style: tt.titleLarge),
                    const SizedBox(height: 14),
                    _grid(context, Bookmarks.instance),
                  ],
                  if (recent.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(wide ? 'Lịch sử' : 'Gần đây', style: tt.titleLarge),
                    const SizedBox(height: 14),
                    Card(
                      child: Column(
                        children: [
                          for (final (i, h) in recent.indexed) ...[
                            if (i > 0) const Divider(indent: 64),
                            ListTile(
                              leading: SiteIcon(h.url, size: 32),
                              title: Text(h.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(hostOf(h.url), style: TextStyle(color: cs.onSurfaceVariant)),
                              onTap: () => Tabs.instance.current.load(h.url),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
          if (!wide || item.kind == WidgetKind.off) return main;
          return Row(
            children: [
              Expanded(
                flex: 9,
                child: Padding(
                  // Chừa chỗ cho thanh công cụ nổi ở dưới (nếu có); bàn phím mở thì thanh đó tự ẩn.
                  padding: EdgeInsets.fromLTRB(
                    20,
                    24,
                    0,
                    MediaQuery.viewInsetsOf(context).bottom > 0
                        ? 12
                        : isBigScreen(context)
                        ? MediaQuery.paddingOf(context).bottom + 20
                        : 84,
                  ),
                  child: WidgetPanel(space: space, item: item),
                ),
              ),
              Expanded(flex: 11, child: main),
            ],
          );
        },
      ),
    ),
  );

  static Widget _grid(BuildContext context, Bookmarks store, [String folder = '']) => GridView.extent(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    padding: EdgeInsets.zero,
    maxCrossAxisExtent: 96,
    mainAxisExtent: 100,
    crossAxisSpacing: 8,
    children: [
      for (final b in store.inFolder(folder))
        _tile(
          SiteIcon(b.url, size: 60),
          b.label,
          onTap: () {
            if (folder.isNotEmpty) Navigator.pop(context);
            Tabs.instance.current.load(b.url);
          },
          onLongPress: store.items.isEmpty
              ? null
              : () async {
                  if (await confirmDialog('Bỏ yêu thích?', b.label, ok: 'Bỏ', danger: true)) {
                    await store.toggle(b.url, b.title);
                  }
                },
        ),
      if (folder.isEmpty)
        for (final f in store.folders)
          _tile(
            Builder(
              builder: (context) {
                final cs = Theme.of(context).colorScheme;
                return Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: .18),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(Icons.folder_rounded, size: 32, color: cs.primary),
                );
              },
            ),
            f,
            onTap: () => _openFolder(context, store, f),
          ),
    ],
  );

  static Widget _tile(Widget icon, String label, {required VoidCallback onTap, VoidCallback? onLongPress}) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          children: [
            icon,
            const SizedBox(height: 7),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
          ],
        ),
      );

  static void _openFolder(BuildContext context, Bookmarks store, String folder) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => SafeArea(
      child: ListenableBuilder(
        listenable: store,
        builder: (context, _) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(folder, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 14),
              _grid(context, store, folder),
            ],
          ),
        ),
      ),
    ),
  );
}
