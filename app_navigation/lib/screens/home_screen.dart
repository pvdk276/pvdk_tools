import 'package:flutter/material.dart';

import '../core/api.dart';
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
  PlaceCategory _category = PlaceCategory.all.first;
  List<Place>? _places;
  Object? _error;
  bool _loading = false;
  int _radius = 3000;

  @override
  void initState() {
    super.initState();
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
      var items = await NavApi.instance.nearby(category: code, lat: pos.latitude, lng: pos.longitude, radius: _radius);
      // Vùng ít địa điểm (ngoại thành, cao tốc): tự mở rộng bán kính một lần.
      if (items.isEmpty && _radius < 10000) {
        items = await NavApi.instance.nearby(category: code, lat: pos.latitude, lng: pos.longitude, radius: 10000);
      }
      if (!mounted || code != _category.code) return;
      setState(() => _places = items);
    } catch (e) {
      if (!mounted || code != _category.code) return;
      setState(() => _error = e);
    } finally {
      if (mounted && code == _category.code) setState(() => _loading = false);
    }
  }

  void _select(PlaceCategory c) {
    if (c.code == _category.code) return;
    setState(() {
      _category = c;
      _places = null;
    });
    _load();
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
        tooltip: 'App bản đồ để dẫn đường',
        icon: const Icon(Icons.map_outlined),
        onPressed: () => chooseDefaultMapApp(context),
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
                      Row(
                        children: [
                          for (final c in PlaceCategory.all)
                            Expanded(
                              child: _CategoryButton(category: c, selected: c.code == _category.code, compact: narrow || short, onTap: () => _select(c)),
                            ),
                        ],
                      ),
                      SectionHeader(
                        '${_category.label} gần bạn',
                        trailing: DropdownButton<int>(
                          value: _radius,
                          underline: const SizedBox(),
                          isDense: true,
                          items: const [
                            DropdownMenuItem(value: 1000, child: Text('1 km')),
                            DropdownMenuItem(value: 3000, child: Text('3 km')),
                            DropdownMenuItem(value: 5000, child: Text('5 km')),
                            DropdownMenuItem(value: 10000, child: Text('10 km')),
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
                category.label,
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
