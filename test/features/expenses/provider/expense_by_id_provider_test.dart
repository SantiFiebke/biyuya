import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/repositories/expense_repository_base.dart';
import 'package:biyuya/src/features/expenses/provider/expense_by_id_provider.dart';
import 'package:biyuya/src/features/expenses/provider/expense_repository_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multiple_result/multiple_result.dart';

import '../../../helpers/test_helpers.dart';

/// Only `getExpenseById` is exercised; every other member falls through to
/// [Fake]'s no-such-method (throwing if ever called).
class FakeExpenseRepository extends Fake implements ExpenseRepositoryBase {
  FakeExpenseRepository(this.result);

  final Result<Expense?, ExpenseFailure> result;

  @override
  Future<Result<Expense?, ExpenseFailure>> getExpenseById({required int id}) =>
      Future.syncValue(result);
}

void main() {
  ProviderContainer makeContainer(Result<Expense?, ExpenseFailure> result) {
    final container = ProviderContainer(
      overrides: [
        expenseRepositoryProvider.overrideWithValue(
          FakeExpenseRepository(result),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('expenseByIdProvider', () {
    test('returns the expense for an existing id', () async {
      final expense = makeExpense(id: 7, amount: 42);
      final container = makeContainer(
        Success<Expense?, ExpenseFailure>(expense),
      );
      final sub = container.listen(expenseByIdProvider(id: 7), (_, _) {});
      addTearDown(sub.close);

      final loaded = await container.read(expenseByIdProvider(id: 7).future);

      expect(loaded, expense);
    });

    test('returns null when the repository reports not-found', () async {
      final container = makeContainer(
        const Success<Expense?, ExpenseFailure>(null),
      );
      final sub = container.listen(expenseByIdProvider(id: 99), (_, _) {});
      addTearDown(sub.close);

      final loaded = await container.read(expenseByIdProvider(id: 99).future);

      expect(loaded, isNull);
    });

    test('surfaces a StateError when the repository fails', () async {
      final container = makeContainer(
        const Error<Expense?, ExpenseFailure>(ExpenseFailure('boom')),
      );
      final sub = container.listen(expenseByIdProvider(id: 1), (_, _) {});
      addTearDown(sub.close);

      // handleError rethrows the typed failure as a StateError.
      await expectLater(
        container.read(expenseByIdProvider(id: 1).future),
        throwsA(isA<StateError>()),
      );
    });
  });
}
