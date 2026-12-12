import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/location.dart';
import '../core/notes.dart';
import '../core/road_area.dart';
import '../core/road_tracker.dart';
import '../screens/custom_signs_screen.dart' show PointPickScreen;

/// Giá trị riêng trả từ hộp thoại khi bấm "Xóa" (so bằng identical, không trùng chữ người dùng gõ).
const _deleteToken = '\u0000delete';

/// Tên đường tại [at]: hỏi máy chủ, mất mạng thì tra dữ liệu đường đã tải trên máy. null = không tra được (giữ tên cũ);
/// (name: null) = đường chưa có tên.
Future<({String? name})?> streetAt(LatLng at) async {
  try {
    final r = await NavApi.instance.road(lat: at.latitude, lng: at.longitude);
    if (r.source != 'unavailable') return (name: r.street);
  } catch (_) {
    // Mất mạng: thử dữ liệu trên máy.
  }
  final local = RoadArea.instance.match(at.latitude, at.longitude, null);
  return local == null ? null : (name: local.street);
}

/// Hộp thoại ghi chú:
/// - Sửa [note]: nội dung + vị trí (chọn lại trên bản đồ, tự cập nhật tên đường).
/// - Thêm mới tại [at] (vd nhấn giữ trên bản đồ), hoặc tại vị trí xe nếu [at] null — đổi chỗ được bằng
///   "Chọn trên bản đồ".
Future<void> editNote(BuildContext context, {RoadNote? note, LatLng? at}) async {
  final n = note;
  final ctrl = TextEditingController(text: n?.text ?? '');
  // Điểm đã chọn (bản đồ / [at]); null = giữ nguyên (sửa) hoặc vị trí xe (thêm mới).
  LatLng? picked = at;
  // Tên đường tại điểm đã chọn (tra xong mới có).
  ({String? name})? pickedStreet;
  var lookingUp = false;
  // Chạy trong hộp thoại: tra tên đường cho điểm [p].
  Future<void> lookup(LatLng p, void Function(VoidCallback) setLocal, bool Function() alive) async {
    setLocal(() => lookingUp = true);
    final name = await streetAt(p);
    // Đã chọn lại chỗ khác trong lúc tra: bỏ kết quả cũ.
    if (!alive() || picked != p) return;
    setLocal(() {
      lookingUp = false;
      pickedStreet = name;
    });
  }

  var started = false;
  final text = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(n != null ? 'Sửa ghi chú' : (at != null ? 'Ghi chú tại điểm này' : 'Ghi chú tại vị trí này')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: ctrl,
            autofocus: n == null,
            maxLines: 3,
            minLines: 1,
            decoration: const InputDecoration(hintText: 'vd Hay có ổ gà, đường hẹp, hay ngập khi mưa'),
          ),
          const SizedBox(height: 12),
          StatefulBuilder(
            builder: (ctx, setLocal) {
              if (!started) {
                started = true;
                // Mở từ bản đồ: tra tên đường của điểm đó ngay.
                final p = picked;
                if (p != null) WidgetsBinding.instance.addPostFrameCallback((_) => lookup(p, setLocal, () => ctx.mounted));
              }
              final p = picked;
              final String where;
              if (lookingUp) {
                where = 'Đang tra tên đường…';
              } else if (p == null) {
                where = n != null
                    ? (n.street ?? 'Vị trí lúc ghi')
                    : ['Vị trí hiện tại', ?RoadTracker.instance.info?.street].join(' · ');
              } else {
                final street = pickedStreet == null ? (n?.street ?? 'Điểm đã chọn') : (pickedStreet!.name ?? 'Đường chưa có tên');
                where = [
                  street,
                  if (n != null) 'dời ${formatDistance(LocationService.distance(n.lat, n.lng, p.latitude, p.longitude))}',
                ].join(' · ');
              }
              return Row(
                children: [
                  Icon(Icons.location_on_rounded, size: 20, color: p == null ? const Color(0xFF8E8E93) : const Color(0xFFFF3B30)),
                  const SizedBox(width: 6),
                  Expanded(child: Text(where, maxLines: 2, overflow: TextOverflow.ellipsis)),
                  TextButton.icon(
                    onPressed: () async {
                      final here = RoadTracker.instance.position ?? LocationService.last;
                      final start =
                          picked ??
                          (n != null ? LatLng(n.lat, n.lng) : null) ??
                          (here != null ? LatLng(here.latitude, here.longitude) : const LatLng(21.0285, 105.8542));
                      final p = await Navigator.push<LatLng>(
                        ctx,
                        MaterialPageRoute(
                          builder: (_) => PointPickScreen(start: start, title: 'Vị trí ghi chú', confirmLabel: 'Đặt ghi chú ở đây'),
                        ),
                      );
                      if (p == null || !ctx.mounted) return;
                      setLocal(() {
                        picked = p;
                        pickedStreet = null;
                      });
                      await lookup(p, setLocal, () => ctx.mounted);
                    },
                    icon: const Icon(Icons.edit_location_alt_rounded, size: 20),
                    label: Text(n != null ? 'Sửa trên bản đồ' : 'Chọn trên bản đồ'),
                  ),
                ],
              );
            },
          ),
        ],
      ),
      actions: [
        if (n != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFFF3B30)),
            onPressed: () => Navigator.pop(ctx, _deleteToken),
            child: const Text('Xóa'),
          ),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Lưu')),
      ],
    ),
  );
  ctrl.dispose();
  if (!context.mounted) return;
  if (n != null && identical(text, _deleteToken)) return deleteNote(context, n);
  if (text == null || text.trim().isEmpty) return;
  final p = picked;
  if (n != null) {
    return Notes.instance.edit(
      n,
      text,
      lat: p?.latitude,
      lng: p?.longitude,
      newStreet: pickedStreet != null,
      street: pickedStreet?.name,
    );
  }
  final messenger = ScaffoldMessenger.of(context);
  try {
    // Gõ cả câu lệnh ("ghi chú đoạn này hẹp") cũng được: tách lấy nội dung.
    final parsed = Notes.parseCommand(text);
    final content = parsed == null || parsed.isEmpty ? text : parsed;
    if (p != null) {
      await Notes.instance.addAt(content, lat: p.latitude, lng: p.longitude, street: pickedStreet?.name);
      messenger.showSnackBar(const SnackBar(content: Text('Đã lưu ghi chú tại điểm đã chọn.')));
    } else {
      await Notes.instance.addHere(content, street: RoadTracker.instance.info?.street);
      messenger.showSnackBar(const SnackBar(content: Text('Đã lưu ghi chú tại vị trí hiện tại.')));
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
  }
}

/// Xóa một ghi chú, hiện thanh "Hoàn tác" vài giây.
Future<void> deleteNote(BuildContext context, RoadNote n) async {
  final messenger = ScaffoldMessenger.of(context);
  await Notes.instance.remove(n);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('Đã xóa ghi chú "${n.text}"', maxLines: 1, overflow: TextOverflow.ellipsis),
        duration: const Duration(seconds: 4),
        persist: false,
        action: SnackBarAction(label: 'Hoàn tác', onPressed: () => Notes.instance.restore(n)),
      ),
    );
}

/// Hỏi lại rồi xóa (dùng khi lái xe — chạm nhầm không mất ghi chú).
Future<void> confirmDeleteNote(BuildContext context, RoadNote n) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Xóa ghi chú?'),
      content: Text(n.text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF3B30)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Xóa'),
        ),
      ],
    ),
  );
  if (ok == true && context.mounted) await deleteNote(context, n);
}

/// Xóa tất cả ghi chú (có hỏi lại).
Future<void> confirmDeleteAllNotes(BuildContext context) async {
  final count = Notes.instance.items.length;
  if (count == 0) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Xóa tất cả ghi chú?'),
      content: Text('$count ghi chú sẽ bị xóa trên máy này và trên tài khoản (nếu đã đăng nhập).'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF3B30)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Xóa tất cả'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  await Notes.instance.removeAll();
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Đã xóa $count ghi chú.')));
  }
}
