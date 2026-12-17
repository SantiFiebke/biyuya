import 'package:material_ui/material_ui.dart';

/// Retry-sync button aligned to the end, shown while pending sync exists.
class RetrySyncBar extends StatelessWidget {
  const new({required this.onRetry, super.key});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
        child: TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.sync, size: 16),
          label: const Text('Reintentar sincronización'),
        ),
      ),
    );
  }
}
