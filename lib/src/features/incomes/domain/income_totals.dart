import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';

/// Pure helpers for summing only "countable" incomes.
///
/// A category with [Category.kind] == [CategoryKind.income] makes its incomes
/// countable: they are included in totals.  Null/expense ≠ ingreso.
/// No Flutter dependencies — safe for domain use and unit tests.

/// Ids of categories whose [Category.kind] is exactly income.
/// These are the categories included in income totals.
Set<int> includedCategoryIds(Iterable<Category> categories) {
  return {
    for (final category in categories)
      if (category.kind == CategoryKind.income) category.id,
  };
}

/// Sum of amounts of [incomes] whose categoryId is in the included set.
double sumCountableIncomes(
  Iterable<Income> incomes,
  Set<int> includedCategoryIds,
) {
  return incomes.fold(
    0,
    (total, income) => includedCategoryIds.contains(income.categoryId)
        ? total + income.amount
        : total,
  );
}

/// Convenience: [includedCategoryIds] derived from [categories] on the fly.
double sumCountableBy(Iterable<Income> incomes, Iterable<Category> categories) {
  return sumCountableIncomes(incomes, includedCategoryIds(categories));
}
