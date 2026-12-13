import 'dart:async';

import 'package:biyuya/src/navigation/domain/domain.dart';
import 'package:go_router/go_router.dart';

/// Concrete implementation of [NavigatorBase] that delegates
/// navigation to GoRouter.
class GoRouterNavigator implements NavigatorBase {
  const GoRouterNavigator(this._router);

  final GoRouter _router;

  @override
  void go(String location, {Object? extra}) =>
      _router.go(location, extra: extra);

  @override
  void goNamed(
    String name, {
    Map<String, String> pathParameters = const {},
    Map<String, dynamic> queryParameters = const {},
    Object? extra,
  }) {
    _router.goNamed(
      name,
      pathParameters: pathParameters,
      queryParameters: queryParameters,
      extra: extra,
    );
  }

  @override
  void push(String location, {Object? extra}) =>
      _router.push(location, extra: extra);

  @override
  void pushNamed(
    String name, {
    Map<String, String> pathParameters = const {},
    Map<String, dynamic> queryParameters = const {},
    Object? extra,
  }) {
    final pushResult = _router.pushNamed<String>(
      name,
      pathParameters: pathParameters,
      queryParameters: queryParameters,
      extra: extra,
    );
    unawaited(pushResult);
  }

  @override
  void replace(String location, {Object? extra}) {
    final replaceResult = _router.replace<Object?>(location, extra: extra);
    unawaited(replaceResult);
  }
}
