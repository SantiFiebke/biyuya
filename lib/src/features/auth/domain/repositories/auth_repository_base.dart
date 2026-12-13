import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/core/domain/failure.dart';
import 'package:biyuya/src/features/auth/domain/entities/household.dart';
import 'package:equatable/equatable.dart';
import 'package:multiple_result/multiple_result.dart';

/// Domain-level failure for authentication operations.
///
/// Transient failures (network timeout, connectivity lost) surface as stream
/// errors so that callers can preserve cached profile state and retry later.
/// Non-transient failures (missing profile, auth token revoked) yield null so
/// the UI treats them as a clean "no session" boundary.
final class AuthFailure with Equatable implements Failure {
  const AuthFailure(this.message);
  @override
  final String message;

  /// Whether this failure is transient and should be surfaced as a stream error
  /// rather than swallowed as null.  Network-timeout / connection-lost / socket-
  /// closure failures are transient because they may recover on retry without
  /// invalidating the user's cached profile.
  bool get isTransient => _isTransientPattern.hasMatch(message);

  // Regex heuristics for network-layer failures (case-insensitive).
  static final _isTransientPattern = RegExp(
    r'(timeout|timed?\s*out|[Cc]onnection\s*lost|[Cc]onnectio'
    r'n\s*[Ee]rror|[Ss]ocket\s*(ex[ae]ption|error)|[Nn]etwork|[Ii]nternet)'
    r'|\(os\s*error\s*\d+\)|\[Errno\s*\d+\]',
    caseSensitive: false,
  );

  @override
  List<Object?> get props => [message];

  @override
  String toString() => message;
}

abstract interface class AuthRepositoryBase {
  Stream<UserProfile?> get onAuthStateChanged;

  /// Escucha cambios en el perfil del usuario (ej: household_id modificado)
  Stream<UserProfile?> onProfileChanged({required String userId});

  /// Registro técnico con Email y Password
  Future<Result<UserProfile, AuthFailure>> signUpWithEmailPassword({
    required String email,
    required String password,
    required String name,
    required String lastName,
    required bool acceptedTerms,
  });

  /// Login tradicional
  Future<Result<UserProfile, AuthFailure>> signInWithEmailPassword({
    required String email,
    required String password,
  });

  /// Cierre de sesión y limpieza local
  Future<Result<void, AuthFailure>> signOut();

  /// Obtiene el perfil de un usuario por su ID único de Auth
  Future<Result<UserProfile, AuthFailure>> getUserProfile(String userId);

  /// Fase Onboarding: Crea un nuevo hogar e inmediatamente vincula al usuario
  Future<Result<Household, AuthFailure>> createHousehold({
    required String householdName,
  });

  /// Fase Onboarding: Vincula a un usuario a un hogar existente mediante código de invitación
  Future<Result<UserProfile, AuthFailure>> joinHousehold({
    required String inviteCode,
  });

  /// Obtiene los miembros de un hogar por su ID
  Future<Result<List<UserProfile>, AuthFailure>> getHouseholdMembers({
    required int householdId,
  });

  /// Sale del hogar actual
  Future<Result<void, AuthFailure>> leaveHousehold();

  /// Elimina el hogar actual (solo admin)
  Future<Result<void, AuthFailure>> deleteHousehold();

  /// Elimina la cuenta del usuario actual y todos sus datos
  Future<Result<void, AuthFailure>> deleteAccount();
}
