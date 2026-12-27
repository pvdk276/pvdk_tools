import 'dart:async';

import 'package:flutter/material.dart';

import '../../browser/space_store.dart';
import '../../browser/spaces.dart';
import '../../browser/tabs.dart';
import '../../core/account.dart';
import '../../widgets/common.dart';
import '../../widgets/glass.dart';
import 'crop_screen.dart';
import 'wide_bar.dart';

/// Biểu tượng tròn mang màu của space.
class SpaceIcon extends StatelessWidget {
  const SpaceIcon(this.space, {super.key, this.size = 36});

  final Space space;
  final double size;

  @override
  Widget build(BuildContext context) => _Dot(icon: space.iconData, color: space.tint, size: size);
}

class _Dot extends StatelessWidget {
  const _Dot({required this.icon, required this.color, required this.size});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color.lerp(color, Colors.white, .22)!, color],
      ),
    ),
    child: Icon(icon, size: size * .56, color: Colors.white),
  );
}

/// Nút space ở đầu dải tab (màn hình lớn).
class SpaceButton extends StatelessWidget {
  const SpaceButton({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Spaces.instance,
    builder: (context, _) {
      final s = Spaces.instance.current;
      return Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Tooltip(
          message: 'Space: ${s.name}',
          waitDuration: const Duration(milliseconds: 600),
          child: Material(
            color: s.tint.withValues(alpha: .18),
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => openSpaces(context),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SpaceIcon(s, size: 22),
                    const SizedBox(width: 7),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 96),
                      child: Text(
                        s.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Danh sách space: xổ xuống dưới nút trên màn hình lớn, trượt từ dưới lên trên điện thoại.
void openSpaces(BuildContext context) {
  unawaited(Spaces.instance.sync());
  if (!isBigScreen(context)) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      showDragHandle: false,
      isScrollControlled: true,
      builder: (_) => const SafeArea(minimum: EdgeInsets.all(12), child: _SpacesPanel()),
    );
    return;
  }
  final box = context.findRenderObject()! as RenderBox;
  final at = box.localToGlobal(Offset(0, box.size.height));
  showDialog<void>(
    context: context,
    barrierColor: Colors.black12,
    useSafeArea: false,
    builder: (_) => Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: EdgeInsets.fromLTRB(at.dx + 8, at.dy + 4, 12, 12),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 320), child: const _SpacesPanel()),
      ),
    ),
  );
}

class _SpacesPanel extends StatelessWidget {
  const _SpacesPanel();

  @override
  Widget build(BuildContext context) => Glass(
    borderRadius: BorderRadius.circular(28),
    padding: const EdgeInsets.all(8),
    child: Material(
      type: MaterialType.transparency,
      child: ListenableBuilder(
        listenable: Listenable.merge([Spaces.instance, Tabs.instance]),
        builder: (context, _) {
          final spaces = Spaces.instance;
          final cs = Theme.of(context).colorScheme;
          final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(20));
          final full = spaces.items.length >= Spaces.max;
          return ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              for (final s in spaces.all)
                ListTile(
                  key: ValueKey(s.id),
                  shape: shape,
                  selected: s.id == spaces.current.id,
                  selectedTileColor: s.tint.withValues(alpha: .18),
                  selectedColor: cs.onSurface,
                  leading: SpaceIcon(s),
                  title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    s.isGeneral ? 'Dùng chung cho mọi space' : '${Tabs.instance.countIn(s.id)} tab',
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                  ),
                  trailing: s.isGeneral
                      ? null
                      : IconButton(
                          tooltip: 'Sửa space',
                          icon: const Icon(Icons.edit_rounded, size: 19),
                          onPressed: () => _edit(context, s),
                        ),
                  onTap: () {
                    Navigator.pop(context);
                    spaces.select(s.id);
                  },
                ),
              ListTile(
                shape: shape,
                enabled: !full,
                leading: const SizedBox.square(dimension: 36, child: Icon(Icons.add_rounded)),
                title: const Text('Tạo space'),
                subtitle: full
                    ? const Text('Đã đủ ${Spaces.max} space')
                    : Account.instance.loggedIn
                    ? null
                    : const Text('Đăng nhập để dùng trên máy khác'),
                onTap: () async {
                  if (!await SpaceStore.supported()) return toast(SpaceStore.requirement);
                  if (context.mounted) _edit(context, null);
                },
              ),
              if (spaces.syncError case final error?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text('Chưa đồng bộ được. $error', style: TextStyle(color: cs.error, fontSize: 13)),
                ),
            ],
          );
        },
      ),
    ),
  );

  /// Đóng danh sách rồi mới mở hộp thoại sửa.
  static void _edit(BuildContext context, Space? space) {
    final navigator = Navigator.of(context)..pop();
    showDialog<void>(context: navigator.context, builder: (_) => _SpaceEditor(space));
  }
}

/// Ô tròn chọn được: màu hoặc biểu tượng.
class _Choice extends StatelessWidget {
  const _Choice({required this.tint, required this.label, required this.on, required this.onTap, required this.child});

  final Color tint;
  final String label;
  final bool on;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    label: label,
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: on ? tint : Colors.transparent, width: 2),
        ),
        child: child,
      ),
    ),
  );
}

/// Bảng chọn màu chủ đạo.
class ColorChoices extends StatelessWidget {
  const ColorChoices(this.colors, {super.key, required this.selected, required this.onChanged});

  final List<int> colors;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 4,
    runSpacing: 4,
    children: [
      for (final (i, c) in colors.indexed)
        _Choice(
          tint: Color(0xFF000000 | c),
          label: 'Màu ${i + 1}',
          on: c == selected,
          onTap: () => onChanged(c),
          child: CircleAvatar(radius: 14, backgroundColor: Color(0xFF000000 | c)),
        ),
    ],
  );
}

class _SpaceEditor extends StatefulWidget {
  const _SpaceEditor(this.space);

  /// null = tạo mới.
  final Space? space;

  @override
  State<_SpaceEditor> createState() => _SpaceEditorState();
}

class _SpaceEditorState extends State<_SpaceEditor> {
  late final _name = TextEditingController(text: widget.space?.name);
  late String _icon = widget.space?.icon ?? Space.icons.keys.first;

  /// Space mới: màu đầu tiên chưa space nào dùng.
  late int _color =
      widget.space?.color ??
      Space.colors.firstWhere(
        (c) => Spaces.instance.items.every((s) => s.color != c),
        orElse: () => Space.colors.first,
      );
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _busy) return;
    _busy = true;
    final spaces = Spaces.instance;
    final old = widget.space;
    if (old != null) {
      await spaces.update(old.id, name: name, icon: _icon, color: _color);
    } else if (spaces.items.length >= Spaces.max) {
      // Máy khác vừa tạo thêm trong lúc đang nhập.
      toast('Mỗi tài khoản tối đa ${Spaces.max} space');
    } else {
      spaces.select((await spaces.create(name, _icon, _color)).id);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final s = widget.space!;
    Navigator.pop(context);
    if (!await confirmDialog(
      'Xóa space ${s.name}?',
      'Yêu thích và mật khẩu được chuyển sang space Chung, trong thư mục "${s.name}".\n\n'
          'Tab, lịch sử, ảnh nền và phiên đăng nhập các trang web trong space này bị xóa trên mọi máy của bạn, '
          'không thể hoàn tác.',
      ok: 'Xóa',
      danger: true,
    )) {
      return;
    }
    await Spaces.instance.remove(s);
    toast('Đã xóa space ${s.name}');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tint = Color(0xFF000000 | _color);
    return AlertDialog(
      title: Text(widget.space == null ? 'Tạo space' : 'Sửa space'),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _name,
                autofocus: widget.space == null,
                maxLength: Spaces.maxName,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _save(),
                decoration: InputDecoration(
                  labelText: 'Tên',
                  hintText: 'Công việc',
                  counterText: '',
                  prefixIcon: Padding(
                    padding: const EdgeInsets.all(10),
                    child: _Dot(icon: Space.icons[_icon] ?? Icons.folder_rounded, color: tint, size: 28),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text('Màu', style: TextStyle(color: cs.onSurfaceVariant)),
              const SizedBox(height: 6),
              ColorChoices(Space.colors, selected: _color, onChanged: (c) => setState(() => _color = c)),
              const SizedBox(height: 14),
              Text('Biểu tượng', style: TextStyle(color: cs.onSurfaceVariant)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final e in Space.icons.entries)
                    _Choice(
                      tint: tint,
                      label: e.key,
                      on: e.key == _icon,
                      onTap: () => setState(() => _icon = e.key),
                      child: SizedBox.square(
                        dimension: 30,
                        child: Icon(e.value, size: 21, color: e.key == _icon ? tint : cs.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
              // Space mới: tạo xong đổi nền bằng nút ở trang bắt đầu.
              if (widget.space case final s?) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  icon: const Icon(Icons.wallpaper_rounded),
                  label: const Text('Ảnh nền'),
                  onPressed: () => editBackground(context, s.id),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (widget.space != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: cs.error),
            onPressed: _delete,
            child: const Text('Xóa'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: tint),
          onPressed: _name.text.trim().isEmpty ? null : _save,
          child: Text(widget.space == null ? 'Tạo' : 'Lưu'),
        ),
      ],
    );
  }
}
