import 'dart:async';

import 'package:biyuya/src/core/config/legal_config.dart';
import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/core/presentation/dialogs/confirm_action_dialog.dart';
import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/widgets/empty_view.dart';
import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/core/provider/theme_provider.dart';
import 'package:biyuya/src/features/auth/domain/entities/household_data.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/auth/provider/household_provider.dart';
import 'package:biyuya/src/features/profile/presentation/widgets/delete_household_dialog.dart';
import 'package:biyuya/src/features/settings/presentation/controllers/settings_controller.dart';
import 'package:biyuya/src/navigation/provider/navigation_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

class ProfileView extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authSessionControllerProvider);
    final householdName = ref.watch(householdNameProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Perfil')),
      body: session.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ErrorView(
          title: 'Error de sesión',
          message: friendlyError(error),
          retryLabel: 'Reintentar',
          onRetry: () => ref.invalidate(authSessionControllerProvider),
        ),
        data: (userProfile) => userProfile == null
            ? const EmptyView(
                title: 'No hay sesión activa',
                message: 'Iniciá sesión para ver tu perfil y tus preferencias',
              )
            : ProfileContent(
                userProfile: userProfile,
                householdName: householdName,
              ),
      ),
    );
  }
}

class ProfileContent extends StatelessWidget {
  const new({
    required this.userProfile,
    required this.householdName,
    super.key,
  });

  final UserProfile userProfile;
  final AsyncValue<HouseholdData?> householdName;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _UserInfoCard(userProfile: userProfile),
          const SizedBox(height: 16),
          _HouseholdInfoCard(householdName: householdName),
          const SizedBox(height: 16),
          const _MenuItems(),
          const SizedBox(height: 16),
          const _HouseholdActionsCard(),
          const SizedBox(height: 16),
          const _DeleteAccountTile(),
          const SizedBox(height: 16),
          const _LegalCard(),
          const SizedBox(height: 24),
          const _LogoutButton(),
        ],
      ),
    );
  }
}

class _UserInfoCard extends StatelessWidget {
  const new({required this.userProfile});

  final UserProfile userProfile;

  /// Precompute initials safely to avoid [0] on empty strings.
  String _initials(String name, String lastName) =>
      '${name.isNotEmpty ? name[0] : ''}${lastName.isNotEmpty ? lastName[0] : ''}';

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 32,
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Text(
                _initials(userProfile.name, userProfile.lastName),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${userProfile.name} ${userProfile.lastName}',
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HouseholdInfoCard extends StatelessWidget {
  const new({required this.householdName});

  final AsyncValue<HouseholdData?> householdName;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Hogar',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.home_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: householdName.when(
                    loading: () => const Text('Cargando...'),
                    error: (error, _) => Text(friendlyError(error)),
                    data: (data) => Text(
                      data?.name ?? 'Sin nombre',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuItems extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('Categorías'),
            subtitle: const Text('Gestionar categorías de gastos'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              ref.read(navigatorProvider).push(AppRoute.categories.path);
            },
          ),
          const Divider(height: 1),
          const _ThemeSelector(),
          const Divider(height: 1),
          SwitchListTile(
            secondary: const Icon(Icons.handshake_outlined),
            title: const Text('Liquidación de deudas'),
            subtitle: const Text(
              'Mostrar saldos y transfers entre miembros del hogar',
            ),
            value:
                ref
                    .watch(settingsControllerProvider)
                    .value
                    ?.debtSettlementEnabled ??
                false,
            onChanged: (v) => _toggleDebtSettlement(
              v,
              ref
                      .read(settingsControllerProvider)
                      .value
                      ?.debtSettlementExplainerSeen ??
                  false,
              context,
              ref,
            ),
          ),
          const Divider(height: 1),
          SwitchListTile(
            secondary: const Icon(Icons.trending_up),
            title: const Text('Proyección fin de mes'),
            subtitle: const Text('Estimar cuánto vas a gastar este mes'),
            value:
                ref
                    .watch(settingsControllerProvider)
                    .value
                    ?.monthProjectionEnabled ??
                false,
            onChanged: (v) => _toggleMonthProjection(
              v,
              ref
                      .read(settingsControllerProvider)
                      .value
                      ?.monthProjectionExplainerSeen ??
                  false,
              context,
              ref,
            ),
          ),
        ],
      ),
    );
  }
}

/// Selector de tema: sistema (default), claro u oscuro.
class _ThemeSelector extends ConsumerWidget {
  const new();

  static String _description(ThemeMode mode) => switch (mode) {
    ThemeMode.system => 'Sistema: sigue el tema del dispositivo',
    ThemeMode.light => 'Claro: siempre con tema claro',
    ThemeMode.dark => 'Oscuro: siempre con tema oscuro',
  };

  void _setMode(WidgetRef ref, ThemeMode mode) {
    unawaited(
      ref.read(themeProvider.notifier).setMode(mode).catchError((
        Object e,
        StackTrace s,
      ) {
        // Solo falla la persistencia local: el modo ya cambió en memoria.
      }),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final mode = ref.watch(themeProvider);

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.brightness_6_outlined),
              const SizedBox(width: 16),
              Expanded(child: Text('Tema', style: theme.textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _description(mode),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('Sistema')),
              ButtonSegment(value: ThemeMode.light, label: Text('Claro')),
              ButtonSegment(value: ThemeMode.dark, label: Text('Oscuro')),
            ],
            selected: {mode},
            onSelectionChanged: (selection) => _setMode(ref, selection.first),
          ),
        ],
      ),
    );
  }
}

/// Void callback for the debt settlement switch — never returns a Future from
/// a VoidCallback slot (async-safety rule). Uses unawaited with catchError.
void _toggleDebtSettlement(
  bool newValue,
  bool explainerSeen,
  BuildContext context,
  WidgetRef ref,
) {
  unawaited(
    (() async {
      // Explainer-on-first-enable: if turning ON and not seen yet, ask first.
      var effectiveValue = newValue;
      if (newValue && !explainerSeen) {
        final confirmed = await showConfirmActionDialog(
          context: context,
          title: 'Liquidación de deudas',
          content: 'Si comparten gastos, acá vas a ver quién le debe a quién y cuánto. La app suma lo que pagó cada uno y calcula las transferencias para quedar a mano. ¿La activamos?',
          confirmLabel: 'Activar',
        );
        if (!confirmed || !context.mounted) {
          return;
        }
        effectiveValue = true;
      }

      await ref
          .read(settingsControllerProvider.notifier)
          .setDebtSettlementEnabled(enabled: effectiveValue);
      if (effectiveValue && !explainerSeen) {
        await ref
            .read(settingsControllerProvider.notifier)
            .markDebtSettlementExplainerSeen();
      }
    })().catchError((Object e, StackTrace s) {
      debugPrint('Debt settlement toggle error: $e\n$s');
    }),
  );
}

/// Void callback for the month projection switch — same void seam pattern.
void _toggleMonthProjection(
  bool newValue,
  bool explainerSeen,
  BuildContext context,
  WidgetRef ref,
) {
  unawaited(
    (() async {
      var effectiveValue = newValue;
      if (newValue && !explainerSeen) {
        final confirmed = await showConfirmActionDialog(
          context: context,
          title: 'Proyección fin de mes',
          content: 'Te muestra cuánto vas a gastar al terminar el mes, siguiendo el ritmo que llevás hasta ahora. Ojo: es un cálculo simple, no distingue gastos de una sola vez (tarjetas, servicios, cuotas), así que puede variar. ¿La activamos?',
          confirmLabel: 'Activar',
        );
        if (!confirmed || !context.mounted) {
          return;
        }
        effectiveValue = true;
      }

      await ref
          .read(settingsControllerProvider.notifier)
          .setMonthProjectionEnabled(enabled: effectiveValue);
      if (effectiveValue && !explainerSeen) {
        await ref
            .read(settingsControllerProvider.notifier)
            .markMonthProjectionExplainerSeen();
      }
    })().catchError((Object e, StackTrace s) {
      debugPrint('Month projection toggle error: $e\n$s');
    }),
  );
}

class _HouseholdActionsCard extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userProfile = ref.watch(authSessionControllerProvider).asData?.value;
    final isOwner = userProfile?.isOwner ?? false;
    final hasHousehold = userProfile?.hasHousehold ?? false;

    if (!hasHousehold) {
      return const SizedBox.shrink();
    }

    return Card(
      child: Column(
        children: [
          if (isOwner)
            ListTile(
              leading: Icon(
                Icons.delete_forever_outlined,
                color: Theme.of(context).colorScheme.error,
              ),
              title: const Text('Eliminar hogar'),
              subtitle: const Text('Eliminar hogar y todos sus datos'),
              onTap: () async {
                final name = ref
                    .read(householdNameProvider)
                    .asData
                    ?.value
                    ?.name;
                if (name == null) {
                  if (context.mounted) {
                    context.showErrorSnackBar(
                      'No se pudo obtener el nombre del hogar',
                    );
                  }
                  return;
                }

                final confirmed = await showDeleteHouseholdDialog(
                  context,
                  householdName: name,
                );
                if (!confirmed || !context.mounted) {
                  return;
                }

                final result = await ref
                    .read(authSessionControllerProvider.notifier)
                    .deleteHousehold();
                if (!context.mounted) {
                  return;
                }
                result.when(
                  (_) => context.showSuccessSnackBar('Hogar eliminado'),
                  (failure) =>
                      context.showErrorSnackBar(friendlyError(failure)),
                );
              },
            )
          else
            ListTile(
              leading: Icon(
                Icons.logout_outlined,
                color: Theme.of(context).colorScheme.error,
              ),
              title: const Text('Salir del hogar'),
              subtitle: const Text('Tus gastos quedarán en el hogar'),
              onTap: () async {
                final confirmed = await showConfirmActionDialog(
                  context: context,
                  title: 'Salir del hogar',
                  content: '¿Seguro que querés salir de este hogar? Tus gastos quedarán en el hogar.',
                  confirmLabel: 'Salir',
                  isDestructive: true,
                );
                if (!confirmed || !context.mounted) {
                  return;
                }

                final result = await ref
                    .read(authSessionControllerProvider.notifier)
                    .leaveHousehold();
                if (!context.mounted) {
                  return;
                }
                result.when(
                  (_) => context.showSuccessSnackBar('Saliste del hogar'),
                  (failure) =>
                      context.showErrorSnackBar(friendlyError(failure)),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _DeleteAccountTile extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: ListTile(
        leading: Icon(
          Icons.person_remove_outlined,
          color: Theme.of(context).colorScheme.error,
        ),
        title: const Text('Eliminar cuenta'),
        subtitle: const Text('Elimina tu cuenta y todos tus datos'),
        onTap: () async {
          final confirmed = await showConfirmActionDialog(
            context: context,
            title: 'Eliminar cuenta',
            content: '¿Seguro que querés eliminar tu cuenta? Se borrarán todos tus datos de forma permanente.',
            confirmLabel: 'Eliminar',
            isDestructive: true,
          );
          if (!confirmed || !context.mounted) {
            return;
          }

          final result = await ref
              .read(authSessionControllerProvider.notifier)
              .deleteAccount();
          if (!context.mounted) {
            return;
          }
          result.when((_) {
            ref.read(navigatorProvider).go(AppRoute.login.path);
          }, (failure) => context.showErrorSnackBar(friendlyError(failure)));
        },
      ),
    );
  }
}

class _LegalCard extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Política de privacidad'),
            subtitle: const Text('Cómo usamos tus datos'),
            trailing: const Icon(Icons.open_in_new, size: 20),
            onTap: () {
              unawaited(
                _openExternalUrl(
                  context,
                  LegalConfig.privacyPolicyUrl,
                ).catchError((Object e, StackTrace s) {
                  // Already handled inside _openExternalUrl; silent fail ok.
                }),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Términos y condiciones'),
            subtitle: const Text('Reglas de uso de la app'),
            trailing: const Icon(Icons.open_in_new, size: 20),
            onTap: () {
              unawaited(
                _openExternalUrl(context, LegalConfig.termsUrl).catchError((
                  Object e,
                  StackTrace s,
                ) {
                  // Already handled inside _openExternalUrl; silent fail ok.
                }),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.link_outlined),
            title: const Text('Eliminar cuenta (web)'),
            subtitle: const Text('Pedir la baja desde el navegador'),
            trailing: const Icon(Icons.open_in_new, size: 20),
            onTap: () {
              unawaited(
                _openExternalUrl(
                  context,
                  LegalConfig.accountDeletionUrl,
                ).catchError((Object e, StackTrace s) {
                  // Already handled inside _openExternalUrl; silent fail ok.
                }),
              );
            },
          ),
        ],
      ),
    );
  }
}

Future<void> _openExternalUrl(BuildContext context, String url) async {
  var launched = false;
  try {
    launched = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } on Exception {
    launched = false;
  }
  if (!launched && context.mounted) {
    context.showErrorSnackBar('No se pudo abrir el enlace');
  }
}

class _LogoutButton extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return OutlinedButton.icon(
      onPressed: () async {
        final confirmed = await showConfirmActionDialog(
          context: context,
          title: 'Cerrar sesión',
          content: '¿Seguro que querés cerrar sesión?',
          confirmLabel: 'Cerrar sesión',
          isDestructive: true,
        );
        if (!confirmed || !context.mounted) {
          return;
        }

        try {
          await ref.read(authSessionControllerProvider.notifier).signOut();
        } on Exception catch (e) {
          if (context.mounted) {
            context.showErrorSnackBar(friendlyError(e));
          }
        }
      },
      icon: const Icon(Icons.logout),
      label: const Text('Cerrar sesión'),
      style: OutlinedButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.error,
        side: BorderSide(color: Theme.of(context).colorScheme.error),
      ),
    );
  }
}
