import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/driving_mode.dart';
import '../core/favorites.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/road_tracker.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import '../widgets/open_place.dart';
import 'assistant_screen.dart';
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
    try {
      final pos = await LocationService.current();
      RoadTracker.instance.start();
      if (_category.isFavorites) return; // Danh sách lấy từ máy, chỉ cần vị trí để tính khoảng cách.
      var items = await NavApi.instance.nearby(category: code, lat: pos.latitude, lng: pos.longitude, radius: _radius);
      // Vùng ít địa điểm (ngoại thành, cao tốc): tự mở rộng bán kính một lần.
      final wider = _category.radius >= 20000 ? 50000 : 10000;
      if (items.isEmpty && _radius < wider) {
        items = await NavApi.instance.nearby(category: code, lat: pos.latitude, lng: pos.longitude, radius: wider);
      }
      if (!mounted || code != _category.code) return;
      setState(() => _places = items);
    } catch (e) {
      if (!mounted || code != _category.code) return;
      // Tab Yêu thích vẫn dùng được khi không có vị trí (chỉ thiếu khoảng cách).
      if (!_category.isFavorites) setState(() => _error = e);
    } finally {
      if (mounted && code == _category.code) setState(() => _loading = false);
    }
  }

  void _select(PlaceCategory c) {
    if (c.code == _category.code) return;
    setState(() {
      _category = c;
      _places = null;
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
      final time = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} '
          '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
      await Favorites.instance.add(Place(
        id: '',
        name: street == null ? 'Vị trí đã lưu $time' : '$street ($time)',
        address: street ?? '',
        lat: pos.latitude,
        lng: pos.longitude,
      ));
      messenger.showSnackBar(const SnackBar(content: Text('Đã lưu vị trí hiện tại. Giữ lâu để đổi tên.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _rename(Place p) async {
    final ctrl = TextEditingController(text: p.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đổi tên'),
        content: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(hintText: 'vd Nhà, Công ty')),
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
      IconButton(
        tooltip: 'Chế độ lái xe',
        icon: const Icon(Icons.directions_car_filled_rounded),
        onPressed: DrivingMode.instance.open,
      ),
      ListenableBuilder(
        listenable: DrivingMode.instance,
        builder: (context, _) => PopupMenuButton<String>(
          tooltip: 'Tùy chọn',
          onSelected: (v) {
            switch (v) {
              case 'drive':
                DrivingMode.instance.open();
              case 'auto':
                DrivingMode.instance.setAutoOnCar(!DrivingMode.instance.autoOnCar);
              case 'map':
                chooseDefaultMapApp(context);
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: 'drive',
              child: ListTile(leading: Icon(Icons.directions_car_filled_rounded), title: Text('Bật chế độ lái xe')),
            ),
            CheckedPopupMenuItem(
              value: 'auto',
              checked: DrivingMode.instance.autoOnCar,
              child: const Text('Tự bật khi kết nối Android Auto'),
            ),
            const PopupMenuItem(
              value: 'map',
              child: ListTile(leading: Icon(Icons.map_outlined), title: Text('App bản đồ để dẫn đường')),
            ),
          ],
        ),
      ),
    ];
    return Scaffold(
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _load,
            child: CustomScrollView(
              slivers: [
                if (short)
                  SliverAppBar(
                    pinned: true,
                    title: const Text('Dẫn Đường'),
                    backgroundColor: cs.surfaceContainerLow,
                    surfaceTintColor: Colors.transparent,
                    actions: actions,
                  )
                else
                  SliverAppBar.large(
                    title: const Text('Dẫn Đường'),
                    backgroundColor: cs.surfaceContainerLow,
                    surfaceTintColor: Colors.transparent,
                    actions: actions,
                  ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.list(
                    children: [
                      _SearchBox(
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen())),
                      ),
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
                        _category.isFavorites ? 'Địa điểm yêu thích' : '${_category.label} gần bạn',
                        trailing: _category.isFavorites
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
                                  for (final km in [1, 3, 5, 10, 20, 50])
                                    DropdownMenuItem(value: km * 1000, child: Text('$km km')),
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
    if (_places == null && _loading) {
      return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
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
        SectionCard(
          children: [
            for (final p in items)
              PlaceTile(place: p, icon: _category.icon, color: _category.color, onTap: () => openPlace(context, p)),
          ],
        ),
      ],
    );
  }
}

extension on _HomeScreenState {
  Widget _favorites() => ListenableBuilder(
    listenable: Favorites.instance,
    builder: (context, _) {
      final pos = LocationService.last;
      final items = [
        for (final p in Favorites.instance.items)
          (
            p,
            pos == null || !p.hasLocation ? null : LocationService.distance(pos.latitude, pos.longitude, p.lat!, p.lng!).round(),
          ),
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
                style: TextStyle(fontSize: compact ? 12 : 13, fontWeight: selected ? FontWeight.w600 : FontWeight.w500, color: cs.onSurface),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
