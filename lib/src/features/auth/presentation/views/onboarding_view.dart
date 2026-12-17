import 'dart:async';

import 'package:biyuya/src/core/presentation/dialogs/confirm_action_dialog.dart';
import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/features/auth/domain/repositories/auth_repository_base.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/onboarding_controller.dart';
import 'package:biyuya/src/features/auth/presentation/widgets/create_household_form.dart';
import 'package:biyuya/src/features/auth/presentation/widgets/join_household_form.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class OnboardingView extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<OnboardingView> createState() => _OnboardingViewState();
}

class _OnboardingViewState extends ConsumerState<OnboardingView> {
  int _selectedIndex = 0; // 0 = crear, 1 = unirme

  // A void-returning seam. Do NOT promote this to Future<void> — that
  // reopens the arrow-callback hole when assigned to a ValueChanged slot.
  void _createHousehold(String name) {
    unawaited(
      ref
          .read(onboardingControllerProvider.notifier)
          .createNewHousehold(name)
          .catchError((Object e, StackTrace s) {
            // handled by ref.listen riverpod listener
          }),
    );
  }

  // Same void-seam pattern for the join path.
  void _joinHousehold(String inviteCode) {
    unawaited(
      ref
          .read(onboardingControllerProvider.notifier)
          .joinExistingHousehold(inviteCode)
          .catchError((Object e, StackTrace s) {
            // handled by ref.listen riverpod listener
          }),
    );
  }

  Future<void> _showLogoutDialog(BuildContext context) async {
    final confirmed = await showConfirmActionDialog(
      context: context,
      title: 'Cerrar sesión',
      content: '¿Querés cerrar sesión?',
      confirmLabel: 'Cerrar sesión',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) {
      return;
    }

    try {
      await ref.read(authSessionControllerProvider.notifier).signOut();
    } on AuthFailure catch (e) {
      if (context.mounted) {
        context.showErrorSnackBar(friendlyError(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final onboardingState = ref.watch(onboardingControllerProvider);
    final isLoading = onboardingState.isLoading;

    ref.listen(onboardingControllerProvider, (_, state) {
      state.whenOrNull(
        error: (error, _) {
          context.showErrorSnackBar(friendlyError(error));
        },
      );
    });

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout),
            onPressed: isLoading ? null : () => _showLogoutDialog(context),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Configurar hogar',
                style: Theme.of(context).textTheme.displayMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Creá un hogar nuevo o unite a uno existente',
                style: Theme.of(context).textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 48),

              _OnboardingOptions(
                selectedIndex: _selectedIndex,
                isLoading: isLoading,
                onSelected: (index) => setState(() => _selectedIndex = index),
              ),
              const SizedBox(height: 24),
              if (_selectedIndex == 0)
                CreateHouseholdForm(
                  onSubmit: _createHousehold,
                  isLoading: isLoading,
                )
              else
                JoinHouseholdForm(
                  onSubmit: _joinHousehold,
                  isLoading: isLoading,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnboardingOptions extends StatelessWidget {
  const new({
    required this.selectedIndex,
    required this.isLoading,
    required this.onSelected,
  });

  final int selectedIndex;
  final bool isLoading;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<int>(
      segments: const [
        ButtonSegment(
          value: 0,
          label: Text('Crear hogar'),
          icon: Icon(Icons.add_home),
        ),
        ButtonSegment(
          value: 1,
          label: Text('Unirme'),
          icon: Icon(Icons.group_add),
        ),
      ],
      selected: {selectedIndex},
      onSelectionChanged: isLoading
          ? null
          : (values) => onSelected(values.first),
    );
  }
}
