import 'dart:async';

import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/category_avatar.dart';
import 'package:biyuya/src/core/presentation/widgets/duplicate_warning_badge.dart';
import 'package:biyuya/src/core/presentation/widgets/empty_view.dart';
import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/core/presentation/widgets/pending_badge.dart';
import 'package:biyuya/src/core/presentation/widgets/section_header.dart';
import 'package:biyuya/src/features/auth/domain/entities/household_data.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/auth/provider/household_members_provider.dart';
import 'package:biyuya/src/features/auth/provider/household_provider.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:biyuya/src/features/home/presentation/providers/home_derived_provider.dart';
import 'package:biyuya/src/features/home/presentation/widgets/edit_household_dialog.dart';
import 'package:biyuya/src/features/home/presentation/widgets/first_steps_checklist.dart';
import 'package:biyuya/src/features/home/presentation/widgets/home_goals_card.dart';
import 'package:biyuya/src/features/home/presentation/widgets/invite_code_sheet.dart';
import 'package:biyuya/src/features/home/presentation/widgets/month_projection_card.dart';
import 'package:biyuya/src/features/settings/presentation/controllers/settings_controller.dart';
import 'package:biyuya/src/navigation/provider/navigation_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';

class HomeView extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authSessionControllerProvider);
    final expenses = ref.watch(expenseControllerProvider);
    final household = ref.watch(householdNameProvider);
    final settings = ref.watch(
      settingsControllerProvider.select((s) => s.value),
    );
    final monthProjectionEnabled = settings?.monthProjectionEnabled ?? false;

    // First-steps checklist state (derived here, widget stays dumb).
    final hasExpenses = expenses.value?.isNotEmpty ?? false;
    final memberCount = ref.watch(
      householdMembersProvider.select((s) => s.value?.length ?? 0),
    );
    final hasMembers = memberCount > 1;
    final featureEnabled =
        (settings?.debtSettlementEnabled ?? false) || monthProjectionEnabled;
    final dismissed = settings?.firstStepsDismissed ?? false;
    final allDone = hasExpenses && hasMembers && featureEnabled;
    // Solo el primer load (sin valor previo) oculta el checklist: durante un
    // create/delete el estado es loading CON valor y no debe parpadear.
    final loadingFirstExpenses = expenses.isLoading && !expenses.hasValue;
    final showChecklist = !dismissed && !allDone && !loadingFirstExpenses;

    // Reactive derived state — computed once, re-evaluated when inputs change.
    final homeDerived = ref.watch(homeDerivedProvider);

    final firstStepsItems = [
      FirstStepItem(
        label: 'Registrá tu primer gasto',
        done: hasExpenses,
        onTap: () => ref.read(navigatorProvider).push(AppRoute.expenseNew.path),
      ),
      FirstStepItem(
        label: 'Invitá a alguien a tu hogar',
        done: hasMembers,
        onTap: () {
          final inviteCode = household.value?.inviteCode;
          if (inviteCode == null) {
            return;
          }
          InviteCodeSheet.show(context, inviteCode: inviteCode);
        },
      ),
      FirstStepItem(
        label: 'Activá proyección o liquidación de deudas',
        done: featureEnabled,
        onTap: () => ref.read(navigatorProvider).go(AppRoute.profile.path),
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Biyuya - Cuentas claras')),
      body: session.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ErrorView(
          message: friendlyError(error),
          retryLabel: 'Reintentar',
          onRetry: () => ref.invalidate(authSessionControllerProvider),
        ),
        data: (userProfile) {
          if (userProfile == null) {
            return const SizedBox();
          }
          return _HomeContent(
            expenses: expenses,
            household: household,
            homeDerived: homeDerived,
            showMonthProjection: monthProjectionEnabled,
            showFirstSteps: showChecklist,
            firstStepsItems: firstStepsItems,
            onDismissFirstSteps: () {
              unawaited(
                ref
                    .read(settingsControllerProvider.notifier)
                    .markFirstStepsDismissed(),
              );
            },
            onEditHousehold: () => showEditHouseholdDialog(context, ref),
            onRetryExpenses: () =>
                ref.invalidate(expenseControllerProvider, asReload: true),
            onDeleteExpense: (expense) => _deleteExpense(context, ref, expense),
          );
        },
      ),
    );
  }

  /// Oculta la fila al instante y abre la ventana de undo — sin diálogo.
  void _deleteExpense(BuildContext context, WidgetRef ref, Expense expense) {
    // `deleteExpense` oculta la fila de forma sincrónica antes de su primer
    // await, así el Dismissible sale del árbol en el mismo frame.
    unawaited(
      ref
          .read(expenseControllerProvider.notifier)
          .deleteExpense(id: expense.id),
    );
    context.showUndoSnackBar(
      'Gasto eliminado',
      () => ref.read(expenseControllerProvider.notifier).undoDelete(expense.id),
    );
  }
}

// ---------------------------------------------------------------------------
// Home content (dumb widget — all data comes from parent)
// ---------------------------------------------------------------------------
class _HomeContent extends ConsumerWidget {
  const new({
    required this.expenses,
    required this.household,
    required this.homeDerived,
    required this.showMonthProjection,
    required this.showFirstSteps,
    required this.firstStepsItems,
    required this.onDismissFirstSteps,
    required this.onEditHousehold,
    required this.onRetryExpenses,
    required this.onDeleteExpense,
  });

  final AsyncValue<List<Expense>> expenses;
  final AsyncValue<HouseholdData?> household;
  final HomeDerived homeDerived;
  final bool showMonthProjection;
  final bool showFirstSteps;
  final List<FirstStepItem> firstStepsItems;
  final VoidCallback onDismissFirstSteps;
  final VoidCallback onEditHousehold;
  final VoidCallback onRetryExpenses;
  final ValueChanged<Expense> onDeleteExpense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final derived = homeDerived;
    final categories = ref.watch(
      categoryControllerProvider.select((s) => s.value ?? const <Category>[]),
    );

    return RefreshIndicator(
      // retrySync() flusha el outbox y re-mergea el mes actual desde la red.
      onRefresh: () => ref.read(expenseControllerProvider.notifier).retrySync(),
      child: CustomScrollView(
        // Pull-to-refresh necesita scroll aunque el contenido no llene la vista.
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // 1. Balance card
          SliverToBoxAdapter(
            child: _BalanceCard(
              monthlyTotal: derived.monthlyTotal,
              household: household,
              onEditHousehold: onEditHousehold,
            ),
          ),
          // 1b. First-steps checklist (dismissible onboarding aid)
          if (showFirstSteps)
            SliverToBoxAdapter(
              child: FirstStepsChecklist(
                items: firstStepsItems,
                onDismiss: onDismissFirstSteps,
              ),
            ),
          // 2. Month projection (gasto run-rate, no providers)
          if (showMonthProjection)
            SliverToBoxAdapter(
              child: MonthProjectionCard(
                projectedMonthEnd: derived.projectedMonthEnd,
                daysLeft: derived.daysLeft,
              ),
            ),
          // 3. Quick actions
          const SliverToBoxAdapter(child: _QuickActions()),
          // 3b. Mis metas (se oculta sola si no hay metas activas / sin datos)
          const SliverToBoxAdapter(child: HomeGoalsCard()),
          // 4. Section header
          SliverToBoxAdapter(
            child: SectionHeader(
              title: 'Últimos movimientos',
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              action: TextButton(
                onPressed: () =>
                    ref.read(navigatorProvider).go(AppRoute.expenses.path),
                child: const Text('Ver todos'),
              ),
            ),
          ),
          // 5. Expense list / empty / skeleton
          expenses.when(
            loading: () => const SliverToBoxAdapter(child: _HomeSkeleton()),
            error: (error, _) => SliverToBoxAdapter(
              child: ErrorView(
                title: 'No se pudieron cargar los gastos',
                message: friendlyError(error),
                retryLabel: 'Reintentar',
                onRetry: onRetryExpenses,
              ),
            ),
            data: (list) {
              if (list.isEmpty) {
                return SliverToBoxAdapter(
                  child: EmptyView(
                    title: 'Todavía no hay gastos',
                    message: 'Registrá tu primer gasto para empezar',
                    actionLabel: 'Registrar gasto',
                    onAction: () => ref
                        .read(navigatorProvider)
                        .push(AppRoute.expenseNew.path),
                  ),
                );
              }
              final top5 = derived.recentSorted;
              // Duplicate ids precomputed by provider.
              final duplicateIds = derived.duplicateIds;
              final categoryMap = {for (final c in categories) c.id: c};
              return SliverPadding(
                padding: const EdgeInsets.only(bottom: 80),
                sliver: SliverList.separated(
                  itemCount: top5.length,
                  separatorBuilder: (_, _) => const SizedBox.shrink(),
                  itemBuilder: (_, i) => _ExpenseItem(
                    expense: top5[i],
                    category: categoryMap[top5[i].categoryId],
                    isDuplicate: duplicateIds.contains(top5[i].id),
                    onDelete: () => onDeleteExpense(top5[i]),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1. Balance card
// ---------------------------------------------------------------------------
class _BalanceCard extends StatelessWidget {
  const new({
    required this.monthlyTotal,
    required this.household,
    required this.onEditHousehold,
  });

  final double monthlyTotal;
  final AsyncValue<HouseholdData?> household;
  final VoidCallback onEditHousehold;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      color: cs.primary,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              label:
                  'Gastado este mes: '
                  '${AmountText.formatAmount(monthlyTotal)}',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Gastado este mes',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: cs.onPrimary.withValues(alpha: 0.8),
                    ),
                  ),
                  const SizedBox(height: 4),
                  AmountText(
                    amount: monthlyTotal,
                    color: cs.onPrimary,
                    style: theme.textTheme.headlineLarge?.copyWith(
                      color: cs.onPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // Household row
            household.when(
              loading: () => _HouseholdRow(
                name: 'Hogar',
                inviteCode: null,
                onInvite: null,
                onEdit: onEditHousehold,
              ),
              error: (_, _) => _HouseholdRow(
                name: 'Hogar',
                inviteCode: null,
                onInvite: null,
                onEdit: onEditHousehold,
              ),
              data: (data) => _HouseholdRow(
                name: data?.name ?? 'Hogar',
                inviteCode: data?.inviteCode,
                onInvite: data?.inviteCode != null
                    ? () => InviteCodeSheet.show(
                        context,
                        inviteCode: data!.inviteCode!,
                      )
                    : null,
                onEdit: onEditHousehold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HouseholdRow extends StatelessWidget {
  const new({
    required this.name,
    required this.inviteCode,
    required this.onInvite,
    required this.onEdit,
  });

  final String name;
  final String? inviteCode;
  final VoidCallback? onInvite;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(Icons.home_outlined, color: cs.onPrimary, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            name,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: cs.onPrimary, fontWeight: FontWeight.w600),
          ),
        ),
        if (onInvite != null)
          IconButton(
            icon: Icon(Icons.share_outlined, color: cs.onPrimary, size: 20),
            tooltip: 'Invitar',
            onPressed: onInvite,
          ),
        IconButton(
          icon: Icon(Icons.edit_outlined, color: cs.onPrimary, size: 20),
          tooltip: 'Editar nombre',
          onPressed: onEdit,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Quick actions
// ---------------------------------------------------------------------------
class _QuickActions extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: _QuickAction(
              icon: Icons.add_circle_outline,
              label: 'Nuevo gasto',
              backgroundColor: cs.primaryContainer,
              iconColor: cs.onPrimaryContainer,
              onTap: () {
                unawaited(HapticFeedback.lightImpact());
                ref.read(navigatorProvider).push(AppRoute.expenseNew.path);
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _QuickAction(
              icon: Icons.bar_chart_rounded,
              label: 'Reportes',
              backgroundColor: cs.primaryContainer,
              iconColor: cs.onPrimaryContainer,
              onTap: () {
                unawaited(HapticFeedback.lightImpact());
                ref.read(navigatorProvider).go(AppRoute.reports.path);
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _QuickAction(
              icon: Icons.category_outlined,
              label: 'Categorías',
              backgroundColor: cs.surfaceContainerHighest,
              iconColor: cs.onSurfaceVariant,
              onTap: () {
                unawaited(HapticFeedback.lightImpact());
                ref.read(navigatorProvider).push(AppRoute.categories.path);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.iconColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: backgroundColor,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: iconColor),
            ),
            const SizedBox(height: 8),
            Text(label, style: Theme.of(context).textTheme.labelMedium),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. Expense item
// ---------------------------------------------------------------------------
class _ExpenseItem extends ConsumerWidget {
  const new({
    required this.expense,
    required this.category,
    required this.isDuplicate,
    required this.onDelete,
  });

  final Expense expense;
  final Category? category;
  final bool isDuplicate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expenseColor = Theme.of(context).extension<AppColors>()?.expense;
    final hasBadges =
        isDuplicate || expense.syncStatus != ExpenseSyncStatus.synced;

    return Semantics(
      // El swipe no es accesible por sí solo: expone "Eliminar" al lector.
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Eliminar'): onDelete,
      },
      child: Dismissible(
        key: ValueKey(expense.id),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: AlignmentDirectional.centerEnd,
          padding: const EdgeInsetsDirectional.only(end: 20),
          color: Theme.of(context).colorScheme.error,
          child: Icon(
            Icons.delete,
            color: Theme.of(context).colorScheme.onError,
          ),
        ),
        // deleteExpense() oculta la fila sincrónicamente en el mismo callback.
        onDismissed: (_) => onDelete(),
        child: Card(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 4,
            ),
            isThreeLine: hasBadges,
            leading: CategoryAvatar(
              icon: iconFromCodePoint(category?.icon),
              color: parseCategoryColor(category?.color),
            ),
            title: Text(
              expense.description ?? category?.name ?? 'Sin descripción',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // ponytail: single ellipsized line; long category may ellipsize
                // the date too, acceptable — full data lives in the detail view.
                Text(
                  '${category?.name ?? ''} · ${formatHumanDate(expense.date)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (hasBadges)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (isDuplicate) const DuplicateWarningBadge(),
                        if (expense.syncStatus != ExpenseSyncStatus.synced)
                          const PendingBadge(),
                      ],
                    ),
                  ),
              ],
            ),
            trailing: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 120),
              child: AmountText(amount: expense.amount, color: expenseColor),
            ),
            onTap: () => ref
                .read(navigatorProvider)
                .push(
                  AppRoute.expenseDetail(expense.id.toString()),
                  extra: expense,
                ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Loading skeleton
// ---------------------------------------------------------------------------
class _HomeSkeleton extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          children: [
            // Fake list tiles
            ...List.generate(
              4,
              (_) => const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(radius: 20),
                  title: _SkeletonBox(width: 160, height: 14),
                  subtitle: _SkeletonBox(width: 100, height: 10),
                  trailing: _SkeletonBox(width: 60, height: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonBox extends StatelessWidget {
  const new({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.grey.shade300,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}
