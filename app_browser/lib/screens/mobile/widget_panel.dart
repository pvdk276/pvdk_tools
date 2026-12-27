import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../browser/home_widget.dart';
import '../../browser/tabs.dart';
import '../../browser/web_tab.dart';
import '../../chat/chat_view.dart';
import '../../widgets/common.dart';
import '../../widgets/fullscreen.dart';
import 'family_screen.dart';

/// Khung widget ở cột trái trang bắt đầu (màn hình lớn): tin nhắn, AI hoặc một trang web.
class WidgetPanel extends StatelessWidget {
  const WidgetPanel({super.key, required this.space, required this.item});

  final String space;
  final HomeWidget item;

  @override
  Widget build(BuildContext context) {
    if (item.url == null) {
      return ChatPanel(
        onOpenUrl: (url) => Tabs.instance.current.load(url),
        onSetup: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const FamilyScreen())),
      );
    }
    if (HomeWidgets.instance.held) return const PanelFrame(child: SizedBox.expand());
    final tab = HomeWidgets.instance.panel(space, item.url!);
    return PanelFrame(child: _WebPanel(tab, item, key: ValueKey(tab.id)));
  }
}

class _WebPanel extends StatefulWidget {
  const _WebPanel(this.tab, this.item, {super.key});

  final WebTab tab;
  final HomeWidget item;

  @override
  State<_WebPanel> createState() => _WebPanelState();
}

class _WebPanelState extends State<_WebPanel> {
  final _overlay = OverlayPortalController()..show();

  @override
  void dispose() {
    // Rời trang bắt đầu: trang vẫn được giữ nhưng không phát tiếng ngầm.
    unawaited(widget.tab.pauseMedia());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tab = widget.tab;
    return ListenableBuilder(
      listenable: tab,
      builder: (context, _) => PopScope(
        canPop: tab.fullscreen == null,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) tab.exitFullscreen();
        },
        child: OverlayPortal(
          controller: _overlay,
          // Video toàn màn hình phủ lên cả app, không chỉ trong khung.
          overlayChildBuilder: (_) => ListenableBuilder(
            listenable: tab,
            builder: (_, _) => tab.fullscreen == null
                ? const SizedBox.shrink()
                : Positioned.fill(child: FullscreenVideo(child: tab.fullscreen!)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context, tab),
              SizedBox(
                height: 2,
                child: tab.loading
                    ? LinearProgressIndicator(value: tab.progress == 0 ? null : tab.progress / 100)
                    : const Divider(height: 1),
              ),
              Expanded(child: tab.error == null ? WebViewWidget(controller: tab.controller) : _error(context, tab)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, WebTab tab) {
    Widget button(IconData icon, String tip, VoidCallback onTap) =>
        IconButton(tooltip: tip, visualDensity: VisualDensity.compact, icon: Icon(icon, size: 19), onPressed: onTap);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 8, 6),
      child: Row(
        children: [
          Icon(widget.item.icon, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              widget.item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (tab.canBack && tab.error == null)
            button(Icons.arrow_back_rounded, 'Quay lại', () => unawaited(tab.controller.goBack())),
          button(Icons.home_rounded, 'Về trang đầu của widget', () => unawaited(tab.load(widget.item.url!))),
          button(Icons.refresh_rounded, 'Tải lại', () => unawaited(tab.reload())),
          button(Icons.open_in_full_rounded, 'Mở toàn trang', () => unawaited(Tabs.instance.current.load(tab.url))),
        ],
      ),
    );
  }

  Widget _error(BuildContext context, WebTab tab) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Không mở được ${widget.item.label}', textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(
            tab.error!,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: tab.reload, child: const Text('Thử lại')),
        ],
      ),
    ),
  );
}
