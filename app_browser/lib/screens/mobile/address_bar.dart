import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../browser/bookmarks.dart';
import '../../browser/web_tab.dart';
import '../../core/urls.dart';
import '../../widgets/common.dart';
import '../../widgets/over_page.dart';
import 'search_screen.dart';

/// Ô địa chỉ trên màn hình lớn: gõ ngay tại chỗ, gợi ý xổ xuống bên dưới. Mỗi tab một ô (đặt key theo tab).
class AddressBar extends StatefulWidget {
  const AddressBar(this.tab, {super.key});

  final WebTab tab;

  /// Bắt đầu gõ ở ô đang hiện; null khi màn hình không có ô này.
  static VoidCallback? edit;

  @override
  State<AddressBar> createState() => _AddressBarState();
}

class _AddressBarState extends State<AddressBar> {
  final _text = TextEditingController();
  late final _focus = FocusNode(onKeyEvent: _onKey);
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  bool _editing = false;
  String _initial = '';
  List<PageLink> _items = const [];

  /// Mép dưới của ô trên màn hình.
  double _bottom = 0;

  /// Gợi ý đang chọn bằng phím mũi tên; -1 = dùng chữ đang gõ.
  int _picked = -1;

  WebTab get _tab => widget.tab;

  @override
  void initState() {
    super.initState();
    AddressBar.edit = _start;
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    if (AddressBar.edit == _start) AddressBar.edit = null;
    // Không báo ngay: đang gỡ giao diện.
    if (_editing) scheduleMicrotask(() => pageCovered.value = false);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!_focus.hasFocus) _stop();
  }

  void _start() {
    if (_editing) return _focus.requestFocus();
    final box = context.findRenderObject()! as RenderBox;
    _bottom = box.localToGlobal(Offset(0, box.size.height + 6)).dy;
    _initial = _tab.home ? '' : _tab.url;
    _text.value = TextEditingValue(
      text: _initial,
      selection: TextSelection(baseOffset: 0, extentOffset: _initial.length),
    );
    setState(() => _editing = true);
    _suggest();
    _portal.show();
    pageCovered.value = true;
    // Ô nhập chỉ có sau lượt dựng này.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing) _focus.requestFocus();
    });
  }

  void _stop() {
    if (!_editing || !mounted) return;
    _portal.hide();
    pageCovered.value = false;
    setState(() => _editing = false);
    _focus.unfocus();
  }

  void _suggest() => setState(() {
    _picked = -1;
    _items = suggestPages(_text.text == _initial ? '' : _text.text, private: _tab.private, limit: 8);
  });

  void _open(String url) {
    _stop();
    _tab.load(url);
  }

  void _submit(String v) {
    if (_picked >= 0 && _picked < _items.length) return _open(_items[_picked].url);
    v.trim().isEmpty ? _stop() : _open(toUrl(v));
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    // Đang ghép chữ (gõ tiếng Việt, tiếng Nhật): mũi tên và Esc là của bộ gõ.
    if (e is KeyUpEvent || _text.value.isComposingRangeValid) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.escape:
        _stop();
      case LogicalKeyboardKey.arrowDown when _items.isNotEmpty:
        setState(() => _picked = _picked + 1 >= _items.length ? -1 : _picked + 1);
      case LogicalKeyboardKey.arrowUp when _items.isNotEmpty:
        setState(() => _picked = _picked < 0 ? _items.length - 1 : _picked - 1);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return CompositedTransformTarget(
      link: _link,
      child: LayoutBuilder(
        builder: (context, box) => OverlayPortal(
          controller: _portal,
          overlayChildBuilder: (context) => _suggestions(context, box.maxWidth),
          child: Material(
            color: cs.onSurface.withValues(alpha: .08),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: _editing ? BorderSide(color: cs.primary, width: 1.6) : BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(height: 36, child: _editing ? _field(cs) : _label(cs)),
          ),
        ),
      ),
    );
  }

  Widget _field(ColorScheme cs) => Row(
    children: [
      const SizedBox(width: 14),
      Icon(Icons.search_rounded, size: 16, color: cs.onSurfaceVariant),
      const SizedBox(width: 8),
      Expanded(
        child: TextField(
          controller: _text,
          focusNode: _focus,
          autocorrect: false,
          keyboardType: TextInputType.webSearch,
          textInputAction: TextInputAction.go,
          style: const TextStyle(fontSize: 15),
          decoration: const InputDecoration.collapsed(hintText: 'Tìm hoặc nhập địa chỉ', filled: false),
          onChanged: (_) => _suggest(),
          onSubmitted: _submit,
          onTapOutside: (_) => _stop(),
        ),
      ),
      const SizedBox(width: 14),
    ],
  );

  Widget _label(ColorScheme cs) => InkWell(
    onTap: _start,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Icon(
                _tab.private
                    ? Icons.visibility_off_rounded
                    : _tab.home
                    ? Icons.search_rounded
                    : _tab.url.startsWith('https')
                    ? Icons.lock_rounded
                    : Icons.lock_open_rounded,
                size: 16,
                color: cs.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _tab.home ? 'Tìm hoặc nhập địa chỉ' : hostOf(_tab.url),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _tab.home ? cs.onSurfaceVariant : cs.onSurface, fontSize: 15),
                ),
              ),
            ],
          ),
        ),
        if (_tab.loading && !_tab.home)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: LinearProgressIndicator(
              value: _tab.progress == 0 ? null : _tab.progress / 100,
              minHeight: 2.5,
              backgroundColor: Colors.transparent,
            ),
          ),
      ],
    ),
  );

  Widget _suggestions(BuildContext context, double width) {
    final cs = Theme.of(context).colorScheme;
    return Stack(
      children: [
        // Bấm vào trang web là thôi gõ. Phải có màu (gần như trong suốt): trên macOS vùng không vẽ gì sẽ lọt xuống trang.
        Positioned.fill(
          top: _bottom,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _stop(),
            child: const ColoredBox(color: Color(0x05000000)),
          ),
        ),
        if (_items.isNotEmpty)
          CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.bottomLeft,
            offset: const Offset(0, 6),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                // Cùng vùng với ô nhập: bấm gợi ý không bị tính là bấm ra ngoài.
                child: TextFieldTapRegion(
                  // Nền đặc: phía sau là trang web, macOS không làm mờ được nên chữ sẽ khó đọc.
                  child: Material(
                    color: cs.surfaceContainerHigh,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(color: cs.outlineVariant, width: .6),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .6),
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(6),
                        children: [for (final (i, p) in _items.indexed) _row(cs, p, i == _picked)],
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

  Widget _row(ColorScheme cs, PageLink p, bool picked) => Material(
    color: picked ? cs.onSurface.withValues(alpha: .1) : Colors.transparent,
    borderRadius: BorderRadius.circular(14),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      canRequestFocus: false,
      onTap: () => _open(p.url),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            SiteIcon(p.url, size: 22),
            const SizedBox(width: 12),
            Flexible(
              child: Text(p.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                hostOf(p.url),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
