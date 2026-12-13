/// Contract for pure navigation operations.
///
/// Does NOT include `pop()` — dialogs and widgets use
/// `Navigator.of(context).pop()` directly.
abstract class NavigatorBase {
  void go(String location, {Object? extra});
  void goNamed(
    String name, {
    Map<String, String> pathParameters = const {},
    Map<String, dynamic> queryParameters = const {},
    Object? extra,
  });

  /// Pushes a new route onto the stack.
  void push(String location, {Object? extra});

  /// Pushes a named route onto the stack.
  void pushNamed(
    String name, {
    Map<String, String> pathParameters = const {},
    Map<String, dynamic> queryParameters = const {},
    Object? extra,
  });

  /// Replaces the current route with [location].
  void replace(String location, {Object? extra});
}
