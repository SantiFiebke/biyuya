import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/category_avatar.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/provider/expenses_by_month_provider.dart';
import 'package:biyuya/src/features/reports/domain/entities/insight.dart';
import 'package:biyuya/src/features/reports/domain/insight_expense_diff.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Bottom sheet comparativo de un [Insight]: gastos del mes actual vs los
/// del mes anterior en la misma categoría, con etiquetas `Nuevo`/`Grande`.
class InsightComparisonSheet extends ConsumerWidget {
  const InsightComparisonSheet({
    required this.insight,
    required this.year,
    required this.month,
    super.key,
  });

  final Insight insight;
  final int year;
  final int month;

  static Future<void> show(
    BuildContext context, {
    required Insight insight,
    required int year,
    required int month,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      builder: (_) =>
          InsightComparisonSheet(insight: insight, year: year, month: month),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final previousYear = month == 1 ? year - 1 : year;
    final previousMonth = month == 1 ? 12 : month - 1;

    final currentCategory =
        (ref.watch(expensesByMonthProvider(year: year, month: month)).value ??
                <Expense>[])
            .where((e) => e.categoryId == insight.categoryId)
            .toList();
    final previousCategory =
        (ref
                    .watch(
                      expensesByMonthProvider(
                        year: previousYear,
                        month: previousMonth,
                      ),
                    )
                    .value ??
                <Expense>[])
            .where((e) => e.categoryId == insight.categoryId)
            .toList();

    return _InsightComparisonContent(
      insight: insight,
      current: currentCategory,
      previous: previousCategory,
      tags: classifyInsightExpenses(
        current: currentCategory,
        previous: previousCategory,
      ),
    );
  }
}

class _InsightComparisonContent extends StatelessWidget {
  const _InsightComparisonContent({
    required this.insight,
    required this.current,
    required this.previous,
    required this.tags,
  });

  final Insight insight;
  final List<Expense> current;
  final List<Expense> previous;
  final Map<int, Set<ExpenseDiffTag>> tags;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      expand: false,
      builder: (_, scrollController) => Column(
        children: [
          UnconstrainedBox(
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 12),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.onSurfaceVariant.withAlpha(80),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          _InsightComparisonHeader(insight: insight),
          const Divider(height: 24),
          Expanded(
            child: CustomScrollView(
              controller: scrollController,
              slivers: [
                ..._currentExpensesSlivers(
                  context: context,
                  title: 'Este mes',
                  expenses: current,
                  tags: tags,
                ),
                ..._previousExpensesSlivers(
                  context: context,
                  title: 'Mes anterior',
                  expenses: previous,
                  emptyLabel: 'Sin gastos el mes anterior',
                ),
                const SliverPadding(
                  padding: EdgeInsetsDirectional.only(bottom: 24),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Inline sliver lists — behaviour-preserving extract of former helpers.
  List<Widget> _currentExpensesSlivers({
    required BuildContext context,
    required String title,
    required List<Expense> expenses,
    required Map<int, Set<ExpenseDiffTag>> tags,
  }) {
    final subtotal = expenses.fold<double>(0, (s, e) => s + e.amount);
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
          child: _SectionTitle(
            title: title,
            amount: expenses.isEmpty ? null : subtotal,
          ),
        ),
      ),
      if (expenses.isEmpty)
        const SliverToBoxAdapter()
      else
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (_, i) => _ExpenseRow(
              expense: expenses[i],
              tags: tags[expenses[i].id] ?? const <ExpenseDiffTag>{},
            ),
            childCount: expenses.length,
          ),
        ),
    ];
  }

  List<Widget> _previousExpensesSlivers({
    required BuildContext context,
    required String title,
    required List<Expense> expenses,
    required String emptyLabel,
  }) {
    final subtotal = expenses.fold<double>(0, (s, e) => s + e.amount);
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
          child: _SectionTitle(
            title: title,
            amount: expenses.isEmpty ? null : subtotal,
          ),
        ),
      ),
      if (expenses.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
            child: Text(
              emptyLabel,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        )
      else
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (_, i) => _ExpenseRow(expense: expenses[i], tags: const {}),
            childCount: expenses.length,
          ),
        ),
    ];
  }
}

/// Single expense row inside the comparison bottom sheet.
class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow({required this.expense, required this.tags});

  final Expense expense;
  final Set<ExpenseDiffTag> tags;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final orderedTags = ExpenseDiffTag.values.where(tags.contains);

    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
      child: ListTile(
        contentPadding: EdgeInsetsDirectional.zero,
        title: Text(expense.description ?? 'Sin descripción'),
        subtitle: Padding(
          padding: const EdgeInsetsDirectional.only(top: 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                _dateFormat.format(expense.date),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              ...orderedTags.map(
                (tag) => _DiffTagChip(
                  label: tag == ExpenseDiffTag.nuevo ? 'Nuevo' : 'Grande',
                ),
              ),
            ],
          ),
        ),
        trailing: AmountText(
          amount: expense.amount,
          style: theme.textTheme.titleSmall,
        ),
      ),
    );
  }
}

class _InsightComparisonHeader extends StatelessWidget {
  const _InsightComparisonHeader({required this.insight});

  final Insight insight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color =
        parseCategoryColor(insight.categoryColor) ?? theme.colorScheme.primary;
    final icon = iconFromCodePoint(insight.categoryIcon);
    final appColors = theme.extension<AppColors>();
    final changeColor = insight.isIncrease
        ? (appColors?.expense ?? theme.colorScheme.error)
        : (appColors?.income ?? theme.colorScheme.tertiary);
    final pct = insight.changePct.abs().toStringAsFixed(0);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16, end: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CategoryAvatar(icon: icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(insight.categoryName, style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('Este mes ', style: muted),
                    AmountText(
                      amount: insight.currentAmount,
                      style: theme.textTheme.bodySmall,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    Text(' vs ', style: muted),
                    AmountText(
                      amount: insight.previousAmount,
                      style: theme.textTheme.bodySmall,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          UnconstrainedBox(
            child: Container(
              padding: const EdgeInsetsDirectional.only(
                start: 6,
                end: 6,
                top: 2,
                bottom: 2,
              ),
              decoration: BoxDecoration(
                color: changeColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${insight.isIncrease ? '+' : '-'}$pct%',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: changeColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.amount});

  final String title;

  /// Section subtotal; null for an empty section (no amount to show).
  final double? amount;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        if (amount != null)
          AmountText(
            amount: amount!,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
      ],
    );
  }
}

class _DiffTagChip extends StatelessWidget {
  const _DiffTagChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsetsDirectional.only(
        start: 6,
        end: 6,
        top: 2,
        bottom: 2,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

// Pre-computed formatters — never allocate inside build().
final _dateFormat = DateFormat('dd/MM/yyyy');
