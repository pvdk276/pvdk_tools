import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import '../widgets/open_place.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _text = TextEditingController();
  Timer? _debounce;
  List<Place> _items = const [];
  String? _error;
  bool _loading = false;
  int _seq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(q.trim()));
  }

  Future<void> _search(String q) async {
    final seq = ++_seq;
    if (q.length < 2) {
      setState(() {
        _items = const [];
        _error = null;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final pos = LocationService.last;
      final items = await NavApi.instance.search(q, lat: pos?.latitude, lng: pos?.longitude);
      if (!mounted || seq != _seq) return;
      setState(() {
        _items = items;
        _error = null;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() => _error = '$e');
    } finally {
      if (mounted && seq == _seq) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _text,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Tìm địa điểm, địa chỉ…',
            border: InputBorder.none,
            filled: false,
          ),
          onChanged: _changed,
          onSubmitted: (q) => _search(q.trim()),
        ),
        bottom: _loading ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            MessageView(icon: Icons.cloud_off_rounded, message: _error!, onRetry: () => _search(_text.text.trim()))
          else if (_items.isEmpty && _text.text.trim().length >= 2 && !_loading)
            const MessageView(icon: Icons.search_off_rounded, message: 'Không tìm thấy kết quả.')
          else if (_items.isNotEmpty)
            SectionCard(children: [for (final p in _items) PlaceTile(place: p, onTap: () => openPlace(context, p))]),
        ],
      ),
    );
  }
}
