import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../core/favorites.dart';
import '../core/format.dart';
import '../core/location.dart';
import '../core/models.dart';

/// Thẻ trắng bo góc kiểu iOS grouped list.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(color: cs.surfaceContainerLowest, borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: .5, thickness: .5, indent: 64, color: cs.outlineVariant),
            children[i],
          ],
        ],
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: TextStyle(fontSize: 13, letterSpacing: .3, color: cs.onSurfaceVariant, fontWeight: FontWeight.w500),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class PlaceTile extends StatelessWidget {
  const PlaceTile({super.key, required this.place, required this.onTap, this.icon, this.color});

  final Place place;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = color ?? cs.primary;
    return ListTile(
      onTap: onTap,
      minVerticalPadding: 12,
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(11)),
        child: Icon(icon ?? Icons.place_rounded, color: c, size: 22),
      ),
      title: Text(place.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: place.address.isEmpty ? null : Text(place.address, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (place.distanceM != null)
            Text(formatDistance(place.distanceM), style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w500)),
          FavoriteButton(place: place),
          Icon(Icons.directions_rounded, color: cs.primary),
        ],
      ),
    );
  }
}

/// Thông báo lỗi / trống có nút thử lại (và mở Cài đặt khi quyền vị trí bị tắt hẳn).
class MessageView extends StatelessWidget {
  const MessageView({super.key, required this.icon, required this.message, this.onRetry, this.error});

  final IconData icon;
  final String message;
  final VoidCallback? onRetry;
  final Object? error;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final settings = error is LocationException && (error as LocationException).openSettings;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: cs.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 15)),
          if (onRetry != null || settings) ...[
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: settings ? Geolocator.openAppSettings : onRetry,
              child: Text(settings ? 'Mở Cài đặt' : 'Thử lại'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Nút ☆ thêm / bỏ địa điểm yêu thích.
class FavoriteButton extends StatelessWidget {
  const FavoriteButton({super.key, required this.place});

  final Place place;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Favorites.instance,
      builder: (context, _) {
        final on = Favorites.instance.contains(place);
        return IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: on ? 'Bỏ khỏi yêu thích' : 'Lưu vào yêu thích',
          icon: Icon(on ? Icons.star_rounded : Icons.star_outline_rounded, color: on ? const Color(0xFFFFB300) : null),
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            try {
              final added = await Favorites.instance.toggle(place);
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(added ? 'Đã lưu "${place.name}" vào yêu thích' : 'Đã bỏ khỏi yêu thích')));
            } catch (e) {
              messenger.showSnackBar(SnackBar(content: Text('$e')));
            }
          },
        );
      },
    );
  }
}
