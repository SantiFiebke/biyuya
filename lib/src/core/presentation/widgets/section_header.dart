import 'package:material_ui/material_ui.dart';

/// Bold section title with an optional trailing action.
///
/// Adds no padding of its own unless [padding] is provided, so the caller
/// decides the inset the surrounding screen uses.
class SectionHeader extends StatelessWidget {
  const new({required this.title, this.action, this.padding, super.key});

  final String title;
  final Widget? action;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    final padding = this.padding;
    final style = Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontWeight: FontWeight.bold);

    final row = Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        ?action,
      ],
    );

    return padding == null ? row : Padding(padding: padding, child: row);
  }
}
