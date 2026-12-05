import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/icons.dart';

/// Màu + hoa văn người dùng chọn để phân biệt ví / thẻ.
const markColors = <String>[
  '#0D9488',
  '#2563EB',
  '#7C3AED',
  '#DB2777',
  '#DC2626',
  '#EA580C',
  '#D97706',
  '#16A34A',
  '#0891B2',
  '#475569',
  '#1F2937',
];

const markPatterns = <String, String>{
  'none': 'Trơn',
  'stripes': 'Sọc chéo',
  'dots': 'Chấm bi',
  'grid': 'Ô lưới',
  'waves': 'Gợn sóng',
  'rings': 'Vòng tròn',
  'zigzag': 'Răng cưa',
};

Color? hexColor(String? s) {
  if (s == null || s.length != 7 || !s.startsWith('#')) return null;
  final v = int.tryParse(s.substring(1), radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

/// Màu của ví/thẻ: màu đã chọn, nếu chưa chọn thì màu tự động theo tên.
Color markColor(dynamic o, String? fallbackKey) => hexColor(o?['color']) ?? colorFor(fallbackKey);

/// Có chọn kiểu riêng (màu hoặc hoa văn) hay không.
bool hasMark(dynamic o) => hexColor(o?['color']) != null || (o?['pattern'] ?? 'none') != 'none';

/// Vẽ hoa văn lặp lại; [unit] là khoảng cách cơ bản giữa các họa tiết.
class PatternPainter extends CustomPainter {
  const PatternPainter(this.pattern, this.color, {this.unit = 8});

  final String? pattern;
  final Color color;
  final double unit;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, u = unit;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, u / 5);
    final fill = Paint()..color = color;
    switch (pattern) {
      case 'stripes':
        for (var x = -h; x < w; x += u) {
          canvas.drawLine(Offset(x, h), Offset(x + h, 0), line);
        }
      case 'dots':
        var row = 0;
        for (var y = u / 2; y < h + u; y += u * .9, row++) {
          for (var x = (row.isOdd ? u / 2 : 0.0); x < w + u; x += u) {
            canvas.drawCircle(Offset(x, y), u / 5.5, fill);
          }
        }
      case 'grid':
        line.strokeWidth = math.max(.8, u / 8);
        for (var x = u / 2; x < w; x += u) {
          canvas.drawLine(Offset(x, 0), Offset(x, h), line);
        }
        for (var y = u / 2; y < h; y += u) {
          canvas.drawLine(Offset(0, y), Offset(w, y), line);
        }
      case 'waves':
        for (var y = u / 2; y < h + u; y += u) {
          final p = Path()..moveTo(0, y);
          for (var x = 0.0; x <= w; x += 2) {
            p.lineTo(x, y + math.sin(x / u * math.pi) * u / 4);
          }
          canvas.drawPath(p, line);
        }
      case 'rings':
        final c = Offset(w, h);
        for (var r = u; r < w + h; r += u) {
          canvas.drawCircle(c, r, line);
        }
      case 'zigzag':
        for (var y = u / 2; y < h + u; y += u) {
          final p = Path()..moveTo(0, y);
          var up = true;
          for (var x = u / 2; x <= w + u; x += u / 2, up = !up) {
            p.lineTo(x, y + (up ? -u / 4 : u / 4));
          }
          canvas.drawPath(p, line);
        }
    }
  }

  @override
  bool shouldRepaint(PatternPainter old) => old.pattern != pattern || old.color != color || old.unit != unit;
}

/// Ô biểu tượng của ví/thẻ: nếu đã chọn kiểu riêng thì tô đặc màu + hoa văn trắng, ngược lại như IconBubble.
class MarkBubble extends StatelessWidget {
  const MarkBubble(this.icon, {super.key, required this.color, this.pattern, this.size = 40, this.filled = true});

  final IconData icon;
  final Color color;
  final String? pattern;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .34),
      child: Container(
        width: size,
        height: size,
        color: filled ? color : color.withValues(alpha: .13),
        child: CustomPaint(
          painter: PatternPainter(
            pattern,
            filled ? Colors.white.withValues(alpha: .3) : color.withValues(alpha: .3),
            unit: math.max(5, size / 5),
          ),
          child: Icon(icon, size: size * .52, color: filled ? Colors.white : color),
        ),
      ),
    );
  }
}

/// Bubble cho một ví/thẻ theo dữ liệu (color, pattern) của nó.
Widget markBubbleFor(dynamic o, IconData icon, {String? fallbackKey, double size = 40, Color? override}) {
  return MarkBubble(
    icon,
    color: override ?? markColor(o, fallbackKey),
    pattern: o?['pattern'],
    size: size,
    filled: hasMark(o) && override == null,
  );
}

/// Chọn màu + hoa văn. [color] null = màu tự động theo tên.
class MarkPicker extends StatelessWidget {
  const MarkPicker({
    super.key,
    required this.color,
    required this.pattern,
    required this.onChanged,
    required this.autoColor,
    this.icon = Icons.account_balance_wallet_rounded,
  });

  final String? color;
  final String? pattern;
  final Color autoColor;
  final IconData icon;
  final void Function(String? color, String pattern) onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pat = pattern ?? 'none';
    final c = hexColor(color) ?? autoColor;
    Widget ring(bool selected, Widget child) => Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: selected ? cs.onSurface : Colors.transparent, width: 2),
      ),
      child: child,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            MarkBubble(icon, color: c, pattern: pat, size: 40, filled: color != null || pat != 'none'),
            const SizedBox(width: 10),
            Text('Màu & hoa văn', style: Theme.of(context).textTheme.titleSmall),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            Tooltip(
              message: 'Tự động theo tên',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => onChanged(null, pat),
                child: ring(
                  color == null,
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: cs.surfaceContainerHighest,
                    child: Icon(Icons.auto_awesome_rounded, size: 14, color: autoColor),
                  ),
                ),
              ),
            ),
            for (final hex in markColors)
              InkWell(
                customBorder: const CircleBorder(),
                onTap: () => onChanged(hex, pat),
                child: ring(color?.toUpperCase() == hex, CircleAvatar(radius: 14, backgroundColor: hexColor(hex))),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in markPatterns.entries)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onChanged(color, e.key),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 44,
                      height: 30,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: pat == e.key ? cs.onSurface : Colors.transparent, width: 2),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          color: c,
                          child: CustomPaint(
                            painter: PatternPainter(e.key, Colors.white.withValues(alpha: .4), unit: 7),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      e.value,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: pat == e.key ? FontWeight.w700 : FontWeight.w400,
                        color: pat == e.key ? cs.onSurface : cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
