import 'package:material_ui/material_ui.dart';

/// Placeholder list rows, meant to be rendered inside a `Skeletonizer`
/// (the shimmer is Skeletonizer's job, not this widget's).
class ListSkeleton extends StatelessWidget {
  const new({this.itemCount = 4, this.padding, super.key});

  final int itemCount;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;

    return ListView.builder(
      padding:
          padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: itemCount,
      itemBuilder: (context, index) => ListTile(
        leading: CircleAvatar(radius: 20, backgroundColor: color),
        title: _SkeletonBar(width: 120, height: 16, color: color),
        subtitle: _SkeletonBar(width: 80, height: 12, color: color),
        trailing: _SkeletonBar(width: 60, height: 16, color: color),
      ),
    );
  }
}

class _SkeletonBar extends StatelessWidget {
  const new({required this.width, required this.height, required this.color});

  final double width;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}
