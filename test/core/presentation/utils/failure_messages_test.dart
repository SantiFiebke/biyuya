import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/features/auth/domain/repositories/auth_repository_base.dart';
import 'package:biyuya/src/features/categories/domain/repositories/category_repository_base.dart';
import 'package:biyuya/src/features/expenses/domain/repositories/expense_repository_base.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('friendlyError', () {
    const technical = 'PostgrestException(message: boom, code: 500)';

    test('maps ExpenseFailure without leaking the technical message', () {
      final message = friendlyError(const ExpenseFailure(technical));
      expect(message, contains('gasto'));
      expect(message, isNot(contains(technical)));
    });

    test('maps IncomeFailure without leaking the technical message', () {
      final message = friendlyError(const IncomeFailure(technical));
      expect(message, contains('ingreso'));
      expect(message, isNot(contains(technical)));
    });

    test('maps CategoryFailure without leaking the technical message', () {
      final message = friendlyError(const CategoryFailure(technical));
      expect(message, contains('categoría'));
      expect(message, isNot(contains(technical)));
    });

    test('maps ProjectFailure without leaking the technical message', () {
      final message = friendlyError(const ProjectFailure(technical));
      expect(message, contains('proyecto'));
      expect(message, isNot(contains(technical)));
    });

    test('transient AuthFailure suggests checking connectivity', () {
      expect(
        friendlyError(const AuthFailure('SocketException: timeout')),
        'Sin conexión. Revisá tu internet e intentá de nuevo.',
      );
    });

    test('non-transient AuthFailure asks to sign in again', () {
      expect(
        friendlyError(const AuthFailure('invalid token')),
        'Tu sesión expiró. Volvé a iniciar sesión.',
      );
    });

    test('unknown errors fall back to a generic message', () {
      expect(
        friendlyError(StateError('internal detail')),
        'Algo salió mal. Intentá de nuevo.',
      );
    });
  });
}
