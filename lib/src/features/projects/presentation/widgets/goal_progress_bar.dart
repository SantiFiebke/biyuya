import 'package:material_ui/material_ui.dart';

/// Barra de avance domain-blind: recibe el porcentaje ya calculado, no un
/// `Project`. [value] `null` = indeterminada (evitarla en cards); acá se
/// clampa a 0..1 porque el cálculo de dominio no clampa.
class GoalProgressBar extends StatelessWidget {
  const GoalProgressBar({
    this.value,
    this.color,
    this.minHeight = 6,
    this.semanticsLabel,
    super.key,
  });

  final double? value;
  final Color? color;
  final double minHeight;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final clamped = value?.clamp(0.0, 1.0);
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: clamped,
        minHeight: minHeight,
        color: color,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
    );
    if (semanticsLabel == null) {
      return bar;
    }
    return Semantics(
      label: semanticsLabel,
      value: clamped == null ? null : '${(clamped * 100).round()}%',
      excludeSemantics: true,
      child: bar,
    );
  }
}
