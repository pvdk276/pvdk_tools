import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../core/api.dart';
import '../core/driving_mode.dart';
import '../core/favorites.dart';
import '../core/format.dart';
import '../core/notes.dart';
import '../core/location.dart';
import '../core/nearby_cache.dart';
import '../core/models.dart';
import '../core/road_area.dart';
import '../core/road_tracker.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import '../widgets/note_actions.dart';
import '../widgets/open_place.dart';
import 'assistant_screen.dart';
import 'custom_signs_screen.dart' show PointPickScreen;
import 'settings_screen.dart';
import 'search_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  PlaceCategory _category = PlaceCategory.tabs[1];
  List<Place>? _places;
  Object? _error;
  bool _loading = false;
  int _radius = 3000;

  /// Đang hiện kết quả đã lưu (mất mạng): thời điểm lưu.
  DateTime? _cachedAt;

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// Có địa điểm yêu thích thì mở tab Yêu thích trước, chưa có thì mở Cây xăng.
  Future<void> _start() async {
    await Favorites.instance.load();
    if (!mounted) return;
    if (Favorites.instance.items.isNotEmpty) setState(() => _category = PlaceCategory.favorites);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final code = _category.code;
    Position? pos;
    try {
      pos = await LocationService.current();
      RoadTracker.instance.start();
      if (_category.isLocal) return; // Danh sách lấy từ máy, chỉ cần vị trí để tính khoảng cách.
      var items = await NavApi.instance.nearby(category: code, lat: pos.latitude, lng: pos.longitude, radius: _radius);
      final radius = _radius;
      // Vùng ít địa điểm (ngoại thành, cao tốc): tự mở rộng bán kính một lần.
      final wider = _category.radius >= 20000 ? 50000 : 10000;
      if (items.isEmpty && _radius < wider) {
        items = await NavApi.instance.nearby(category: code, lat: pos.latitude, lng: pos.longitude, radius: wider);
      }
      // Lưu theo bán kính mặc định của nhóm để dùng khi mất mạng.
      if (radius == _category.radius) NearbyCache.instance.save(code, pos.latitude, pos.longitude, items);
      if (!mounted || code != _category.code) return;
      setState(() {
        _places = items;
        _cachedAt = null;
      });
    } catch (e) {
      if (!mounted || code != _category.code) return;
      // Mất mạng: hiện kết quả đã lưu trước đó (nếu có).
      if (pos != null && e is ApiException && e.network) {
        final cached = await NearbyCache.instance.load(code, pos.latitude, pos.longitude);
        if (!mounted || code != _category.code) return;
        if (cached != null && cached.items.isNotEmpty) {
          setState(() {
            _places = cached.items;
            _cachedAt = cached.savedAt;
          });
          return;
        }
      }
      // Tab Yêu thích vẫn dùng được khi không có vị trí (chỉ thiếu khoảng cách).
      if (!_category.isLocal) setState(() => _error = e);
    } finally {
      if (mounted && code == _category.code) setState(() => _loading = false);
    }
  }

  void _select(PlaceCategory c) {
    if (c.code == _category.code) return;
    setState(() {
      _category = c;
      _places = null;
      _cachedAt = null;
      _radius = c.radius;
    });
    _load();
  }

  /// Lưu chỗ đang đứng (vd nơi vừa đỗ xe) vào yêu thích.
  Future<void> _saveHere() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pos = await LocationService.current();
      final street = RoadTracker.instance.info?.street;
      final now = DateTime.now();
      final time =
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} '
          '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
      await Favorites.instance.add(
        Place(
          id: '',
          name: street == null ? 'Vị trí đã lưu $time' : '$street ($time)',
          address: street ?? '',
          lat: pos.latitude,
          lng: pos.longitude,
        ),
      );
      messenger.showSnackBar(const SnackBar(content: Text('Đã lưu vị trí hiện tại. Giữ lâu để đổi tên.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// Giá trị riêng trả từ hộp thoại khi bấm "Xóa" (so bằng identical, không trùng chữ người dùng gõ).
  static const _deleteToken = '\u0000delete';

  /// Nhập tay ghi chú mới tại vị trí hiện tại, hoặc sửa nội dung + vị trí (chọn trên bản đồ) của ghi chú [n].
  Future<void> _editNote([RoadNote? n]) async {
    final ctrl = TextEditingController(text: n?.text ?? '');
    // Vị trí mới chọn trên bản đồ (null = giữ nguyên) và tên đường tại đó (tra xong mới có).
    LatLng? moved;
    ({String? name})? movedStreet;
    var lookingUp = false;
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(n == null ? 'Ghi chú tại vị trí này' : 'Sửa ghi chú'),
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
            if (n != null) ...[
              const SizedBox(height: 12),
              StatefulBuilder(
                builder: (ctx, setLocal) {
                  final at = moved;
                  final street = movedStreet == null ? n.street : movedStreet!.name;
                  final where = [
                    if (lookingUp) 'Đang tra tên đường…' else street ?? (at == null ? 'Vị trí lúc ghi' : 'Đường chưa có tên'),
                    if (at != null) 'dời ${formatDistance(LocationService.distance(n.lat, n.lng, at.latitude, at.longitude))}',
                  ].join(' · ');
                  return Row(
                    children: [
                      Icon(Icons.location_on_rounded, size: 20, color: at == null ? const Color(0xFF8E8E93) : const Color(0xFFFF3B30)),
                      const SizedBox(width: 6),
                      Expanded(child: Text(where, maxLines: 2, overflow: TextOverflow.ellipsis)),
                      TextButton.icon(
                        onPressed: () async {
                          final picked = await Navigator.push<LatLng>(
                            ctx,
                            MaterialPageRoute(
                              builder: (_) => PointPickScreen(
                                start: moved ?? LatLng(n.lat, n.lng),
                                title: 'Vị trí ghi chú',
                                confirmLabel: 'Đặt ghi chú ở đây',
                              ),
                            ),
                          );
                          if (picked == null || !ctx.mounted) return;
                          setLocal(() {
                            moved = picked;
                            lookingUp = true;
                          });
                          final name = await _streetAt(picked);
                          // Đã chọn lại chỗ khác trong lúc tra: bỏ kết quả cũ.
                          if (!ctx.mounted || moved != picked) return;
                          setLocal(() {
                            lookingUp = false;
                            if (name != null) movedStreet = name;
                          });
                        },
                        icon: const Icon(Icons.edit_location_alt_rounded, size: 20),
                        label: const Text('Sửa trên bản đồ'),
                      ),
                    ],
                  );
                },
              ),
            ],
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
    if (n != null && identical(text, _deleteToken)) {
      if (mounted) await deleteNote(context, n);
      return;
    }
    if (text == null || text.trim().isEmpty) return;
    if (n != null) {
      return Notes.instance.edit(
        n,
        text,
        lat: moved?.latitude,
        lng: moved?.longitude,
        newStreet: movedStreet != null,
        street: movedStreet?.name,
      );
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      // Gõ cả câu lệnh ("ghi chú đoạn này hẹp") cũng được: tách lấy nội dung.
      final content = Notes.parseCommand(text);
      await Notes.instance.addHere(content == null || content.isEmpty ? text : content, street: RoadTracker.instance.info?.street);
      messenger.showSnackBar(const SnackBar(content: Text('Đã lưu ghi chú tại vị trí hiện tại.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// Tên đường tại [at]: hỏi máy chủ, mất mạng thì tra dữ liệu đường đã tải trên máy. null = không tra được (giữ tên cũ);
  /// (name: null) = đường chưa có tên.
  static Future<({String? name})?> _streetAt(LatLng at) async {
    try {
      final r = await NavApi.instance.road(lat: at.latitude, lng: at.longitude);
      if (r.source != 'unavailable') return (name: r.street);
    } catch (_) {
      // Mất mạng: thử dữ liệu trên máy.
    }
    final local = RoadArea.instance.match(at.latitude, at.longitude, null);
    return local == null ? null : (name: local.street);
  }

  /// Nhấn giữ ghi chú: Sửa / Xóa.
  Future<void> _noteMenu(RoadNote n) async {
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                n.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            ListTile(leading: const Icon(Icons.edit_rounded), title: const Text('Sửa'), onTap: () => Navigator.pop(ctx, 'edit')),
            ListTile(
              leading: const Icon(Icons.delete_rounded, color: Color(0xFFFF3B30)),
              title: const Text('Xóa', style: TextStyle(color: Color(0xFFFF3B30))),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (v == 'edit') return _editNote(n);
    if (v == 'delete') return deleteNote(context, n);
  }

  Future<void> _rename(Place p) async {
    final ctrl = TextEditingController(text: p.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đổi tên'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'vd Nhà, Công ty'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Lưu')),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null) await Favorites.instance.rename(p, name);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Chia đôi màn hình: cửa sổ thấp → tiêu đề nhỏ, nút micro nhỏ; cửa sổ hẹp → nút nhóm gọn hơn.
    final window = MediaQuery.sizeOf(context);
    final short = window.height < 500;
    final narrow = window.width < 360;
    final actions = [
      IconButton(tooltip: 'Chế độ lái xe', icon: const Icon(Icons.directions_car_filled_rounded), onPressed: DrivingMode.instance.open),
      IconButton(
        tooltip: 'Cài đặt',
        icon: const Icon(Icons.settings_rounded),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
      ),
    ];
    return Scaffold(
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _load,
            child: CustomScrollView(
              slivers: [
                // Tiêu đề nằm cùng hàng với các nút (không dùng tiêu đề lớn ở dòng dưới) để dành chỗ cho nội dung.
                SliverAppBar(
                  pinned: true,
                  centerTitle: false,
                  title: Text(
                    'KP Auto',
                    style: TextStyle(fontSize: short ? 20 : 24, fontWeight: FontWeight.w800, letterSpacing: -.3),
                  ),
                  backgroundColor: cs.surfaceContainerLow,
                  surfaceTintColor: Colors.transparent,
                  actions: actions,
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.list(
                    children: [
                      _SearchBox(onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen()))),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: narrow || short ? 76 : 92,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.none,
                          children: [
                            for (final c in PlaceCategory.tabs)
                              SizedBox(
                                width: narrow || short ? 68 : 78,
                                child: _CategoryButton(
                                  category: c,
                                  selected: c.code == _category.code,
                                  compact: narrow || short,
                                  onTap: () => _select(c),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SectionHeader(
                        _category.isFavorites
                            ? 'Địa điểm yêu thích'
                            : _category.isNotes
                            ? 'Ghi chú đoạn đường'
                            : '${_category.label} gần bạn',
                        trailing: _category.isNotes
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Ghi chú bằng giọng nói',
                                    icon: const Icon(Icons.mic_rounded),
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(builder: (_) => const AssistantScreen(listenOnOpen: true, noteMode: true)),
                                    ),
                                  ),
                                  IconButton(tooltip: 'Nhập ghi chú', icon: const Icon(Icons.add_rounded), onPressed: () => _editNote()),
                                  ListenableBuilder(
                                    listenable: Notes.instance,
                                    builder: (context, _) => IconButton(
                                      tooltip: 'Xóa tất cả ghi chú',
                                      icon: const Icon(Icons.delete_sweep_rounded),
                                      onPressed: Notes.instance.items.isEmpty ? null : () => confirmDeleteAllNotes(context),
                                    ),
                                  ),
                                ],
                              )
                            : _category.isFavorites
                            ? TextButton.icon(
                                onPressed: _saveHere,
                                icon: const Icon(Icons.add_location_alt_rounded, size: 20),
                                label: const Text('Lưu chỗ này'),
                              )
                            : DropdownButton<int>(
                                value: _radius,
                                underline: const SizedBox(),
                                isDense: true,
                                items: [
                                  for (final km in [1, 3, 5, 10, 20, 50]) DropdownMenuItem(value: km * 1000, child: Text('$km km')),
                                ],
                                onChanged: (v) {
                                  if (v == null) return;
                                  setState(() => _radius = v);
                                  _load();
                                },
                              ),
                      ),
                      _results(),
                      SizedBox(height: short ? 84 : 120),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            right: 20,
            bottom: (short ? 14 : 28) + MediaQuery.paddingOf(context).bottom,
            child: GlassIconButton(
              icon: Icons.mic_rounded,
              size: short ? 52 : 64,
              tint: cs.primary,
              tooltip: 'Hỏi trợ lý',
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AssistantScreen())),
            ),
          ),
        ],
      ),
    );
  }

  Widget _results() {
    if (_category.isFavorites) return _favorites();
    if (_category.isNotes) return _notes();
    if (_places == null && _loading) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return MessageView(icon: Icons.location_off_rounded, message: '$_error', onRetry: _load, error: _error);
    }
    final items = _places ?? const <Place>[];
    if (items.isEmpty) {
      return MessageView(icon: Icons.search_off_rounded, message: 'Không có ${_category.label.toLowerCase()} nào gần đây.', onRetry: _load);
    }
    return Column(
      children: [
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        if (_cachedAt != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                const Icon(Icons.cloud_off_rounded, size: 18, color: Color(0xFFFF9500)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Mất mạng — kết quả đã lưu lúc ${_cachedAt!.hour.toString().padLeft(2, '0')}:'
                    '${_cachedAt!.minute.toString().padLeft(2, '0')} ${_cachedAt!.day}/${_cachedAt!.month}',
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        SectionCard(
          children: [
            for (final p in items) PlaceTile(place: p, icon: _category.icon, color: _category.color, onTap: () => openPlace(context, p)),
          ],
        ),
      ],
    );
  }
}

extension on _HomeScreenState {
  Widget _notes() => ListenableBuilder(
    listenable: Notes.instance,
    builder: (context, _) {
      final pos = LocationService.last;
      final notes = Notes.instance.items;
      if (notes.isEmpty) {
        return const MessageView(
          icon: Icons.sticky_note_2_outlined,
          message:
              'Chưa có ghi chú.\nNói hoặc gõ với trợ lý: "ghi chú đoạn đường này hay có ổ gà" — '
              'app lưu kèm vị trí và nhắc khi bạn đi qua.',
        );
      }
      final cs = Theme.of(context).colorScheme;
      return SectionCard(
        children: [
          for (final n in notes)
            Dismissible(
              key: ValueKey('note-${n.id}'),
              direction: DismissDirection.endToStart,
              background: Container(
                color: const Color(0xFFFF3B30),
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 20),
                child: const Icon(Icons.delete_rounded, color: Colors.white),
              ),
              onDismissed: (_) => deleteNote(context, n),
              child: ListTile(
                onTap: () => openPlace(context, Place(id: '', name: n.text, address: n.street ?? '', lat: n.lat, lng: n.lng)),
                onLongPress: () => _noteMenu(n),
                contentPadding: const EdgeInsets.only(left: 16, right: 4),
                minVerticalPadding: 12,
                leading: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: PlaceCategory.notes.color.withValues(alpha: .16),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(PlaceCategory.notes.icon, color: PlaceCategory.notes.color, size: 22),
                ),
                title: Text(
                  n.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  [
                    if (n.street != null) n.street!,
                    '${n.createdAt.day.toString().padLeft(2, '0')}/${n.createdAt.month.toString().padLeft(2, '0')}'
                        ' ${n.createdAt.hour.toString().padLeft(2, '0')}:${n.createdAt.minute.toString().padLeft(2, '0')}',
                  ].join(' · '),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (pos != null)
                      Text(
                        formatDistance(LocationService.distance(pos.latitude, pos.longitude, n.lat, n.lng)),
                        style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w500),
                      ),
                    PopupMenuButton<String>(
                      tooltip: 'Tùy chọn',
                      icon: Icon(Icons.more_vert_rounded, color: cs.onSurfaceVariant),
                      onSelected: (v) => switch (v) {
                        'go' => openPlace(context, Place(id: '', name: n.text, address: n.street ?? '', lat: n.lat, lng: n.lng)),
                        'edit' => _editNote(n),
                        _ => deleteNote(context, n),
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'go',
                          child: ListTile(leading: Icon(Icons.directions_rounded), title: Text('Chỉ đường')),
                        ),
                        PopupMenuItem(
                          value: 'edit',
                          child: ListTile(leading: Icon(Icons.edit_rounded), title: Text('Sửa')),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: ListTile(
                            leading: Icon(Icons.delete_rounded, color: Color(0xFFFF3B30)),
                            title: Text('Xóa', style: TextStyle(color: Color(0xFFFF3B30))),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _favorites() => ListenableBuilder(
    listenable: Favorites.instance,
    builder: (context, _) {
      final pos = LocationService.last;
      final items = [
        for (final p in Favorites.instance.items)
          (p, pos == null || !p.hasLocation ? null : LocationService.distance(pos.latitude, pos.longitude, p.lat!, p.lng!).round()),
      ];
      if (items.isEmpty) {
        return const MessageView(
          icon: Icons.star_outline_rounded,
          message: 'Chưa có địa điểm yêu thích.\nBấm ☆ bên cạnh một địa điểm, hoặc "Lưu chỗ này" để lưu vị trí hiện tại.',
        );
      }
      return SectionCard(
        children: [
          for (final (p, d) in items)
            Dismissible(
              key: ValueKey(Favorites.keyOf(p)),
              direction: DismissDirection.endToStart,
              background: Container(
                color: const Color(0xFFFF3B30),
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 20),
                child: const Icon(Icons.delete_rounded, color: Colors.white),
              ),
              onDismissed: (_) => Favorites.instance.remove(p),
              child: GestureDetector(
                onLongPress: () => _rename(p),
                child: PlaceTile(
                  place: Place(id: p.id, name: p.name, address: p.address, lat: p.lat, lng: p.lng, distanceM: d),
                  icon: PlaceCategory.favorites.icon,
                  color: PlaceCategory.favorites.color,
                  onTap: () => openPlace(context, p),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _SearchBox extends StatelessWidget {
  const _SearchBox({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: cs.onSurfaceVariant),
              const SizedBox(width: 10),
              Text('Tìm địa điểm, địa chỉ…', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 16)),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryButton extends StatelessWidget {
  const _CategoryButton({required this.category, required this.selected, required this.onTap, this.compact = false});

  final PlaceCategory category;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = category.color;
    return Semantics(
      button: true,
      selected: selected,
      label: category.label,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: compact ? 48 : 60,
                height: compact ? 48 : 60,
                decoration: BoxDecoration(
                  color: selected ? c : c.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(compact ? 14 : 18),
                  boxShadow: selected ? [BoxShadow(color: c.withValues(alpha: .35), blurRadius: 14, offset: const Offset(0, 6))] : null,
                ),
                child: Icon(category.icon, size: compact ? 24 : 30, color: selected ? Colors.white : c),
              ),
              SizedBox(height: compact ? 4 : 6),
              Text(
                category.short,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: compact ? 12 : 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: cs.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
