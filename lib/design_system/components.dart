import 'package:flutter/material.dart';

import '../app/theme.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 38});
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    excludeSemantics: true,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: context.colors.accent,
        borderRadius: BorderRadius.circular(size * .28),
      ),
      child: CustomPaint(
        painter: _Mark(Theme.of(context).colorScheme.onPrimary),
      ),
    ),
  );
}

class _Mark extends CustomPainter {
  _Mark(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final factor = size.width / 38;
    canvas.scale(factor);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.1
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(10, 11.5, 18, 16),
        const Radius.circular(3.5),
      ),
      paint,
    );
    canvas.drawLine(const Offset(15, 9), const Offset(15, 14), paint);
    canvas.drawLine(const Offset(23, 9), const Offset(23, 14), paint);
    canvas.drawPath(
      Path()
        ..moveTo(15.6, 20)
        ..lineTo(18, 22.4)
        ..lineTo(22.8, 17.7),
      paint,
    );
  }

  @override
  bool shouldRepaint(_Mark oldDelegate) => oldDelegate.color != color;
}

class Group extends StatelessWidget {
  const Group({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.color,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? context.colors.surface,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(
        MediaQuery.sizeOf(context).width < 640 ? 22 : 16,
      ),
      side: BorderSide(color: context.colors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.title, {super.key, this.action, this.count});
  final String title;
  final Widget? action;
  final int? count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10, left: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -.2,
            ),
          ),
        ),
        if (count != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              '$count',
              style: TextStyle(color: context.colors.muted, fontSize: 13),
            ),
          ),
        ?action,
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.label, {super.key, this.icon = Icons.inbox_outlined});
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    child: Row(
      children: [
        Icon(icon, size: 20, color: context.colors.muted),
        const SizedBox(width: 12),
        Expanded(
          child: Text(label, style: TextStyle(color: context.colors.muted)),
        ),
      ],
    ),
  );
}

Widget divided(BuildContext context, List<Widget> widgets) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    for (var i = 0; i < widgets.length; i++) ...[
      if (i > 0)
        Divider(
          height: 1,
          indent: 16,
          endIndent: 16,
          color: context.colors.line,
        ),
      widgets[i],
    ],
  ],
);

Future<T?> editor<T>(BuildContext context, Widget child) {
  if (MediaQuery.sizeOf(context).width >= 720) {
    return showDialog<T>(
      context: context,
      builder: (context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: child,
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: child,
    ),
  );
}
