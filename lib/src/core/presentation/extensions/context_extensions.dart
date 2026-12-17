import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

extension BuildContextUIExtensions on BuildContext {
  void showErrorSnackBar(String message) {
    final colorScheme = Theme.of(this).colorScheme;
    ScaffoldMessenger.of(this)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: colorScheme.onError),
                ),
              ),
              Semantics(
                button: true,
                label: 'Copiar error',
                child: ConstrainedBox(
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: message));
                      // Silent confirmation — the message itself never changes.
                      await HapticFeedback.selectionClick();
                    },
                    child: Center(
                      child: Icon(Icons.copy, color: colorScheme.onError),
                    ),
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void showSuccessSnackBar(String message) {
    final colorScheme = Theme.of(this).colorScheme;
    ScaffoldMessenger.of(this)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.check_circle_outline, color: colorScheme.onSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: colorScheme.onSecondary),
                ),
              ),
            ],
          ),
          backgroundColor: colorScheme.secondary,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void showUndoSnackBar(String message, VoidCallback onUndo) {
    final colorScheme = Theme.of(this).colorScheme;
    ScaffoldMessenger.of(this)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            spacing: 12,
            children: [
              Icon(Icons.check_circle_outline, color: colorScheme.onSecondary),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: colorScheme.onSecondary),
                ),
              ),
            ],
          ),
          backgroundColor: colorScheme.secondary,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
          action: SnackBarAction(
            label: 'Deshacer',
            textColor: colorScheme.onSecondary,
            onPressed: onUndo,
          ),
        ),
      );
  }
}
