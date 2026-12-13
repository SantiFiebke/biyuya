import 'dart:async';

import 'package:biyuya/src/features/auth/provider/household_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showEditHouseholdDialog(BuildContext context, WidgetRef ref) =>
    showDialog<void>(
      context: context,
      builder: (context) =>
          _EditHouseholdDialog(ref: ref, navigator: Navigator.of(context)),
    );

class _EditHouseholdDialog extends StatefulWidget {
  const _EditHouseholdDialog({required this.ref, required this.navigator});

  final WidgetRef ref;
  final NavigatorState navigator;

  @override
  State<_EditHouseholdDialog> createState() => _EditHouseholdDialogState();
}

class _EditHouseholdDialogState extends State<_EditHouseholdDialog> {
  late final _controller = TextEditingController(
    text: widget.ref.read(householdNameProvider).value?.name ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      return;
    }
    await widget.ref.read(householdNameProvider.notifier).updateName(name);
    if (!mounted) {
      return;
    }
    widget.navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Editar nombre del hogar'),
      content: TextField(
        controller: _controller,
        decoration: const InputDecoration(labelText: 'Nombre'),
        autofocus: true,
        textCapitalization: TextCapitalization.words,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => unawaited(
            _save().catchError((Object e) {
              // Update failure surfaced by the notifier.
            }),
          ),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
