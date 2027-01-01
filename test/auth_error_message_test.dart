import 'package:catholic_habits/models/app_user.dart';
import 'package:catholic_habits/providers/auth_provider.dart';
import 'package:catholic_habits/services/auth_service.dart';
import 'package:catholic_habits/services/user_profile_service.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter_test/flutter_test.dart';

class _FailingAuthService implements AuthService {
  _FailingAuthService(this.error);

  final Object error;

  @override
  Stream<AppUser?> authStateChanges() => const Stream.empty();

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async => throw error;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedProfileService implements UserProfileService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<String?> messageFor(Object error) async {
    final provider = AuthProvider(
      authService: _FailingAuthService(error),
      profileService: _UnusedProfileService(),
    );
    addTearDown(provider.dispose);

    expect(await provider.signIn(email: 'a@b.c', password: 'x'), isFalse);
    return provider.error;
  }

  test('explains a wrong password', () async {
    expect(
      await messageFor(FirebaseAuthException(code: 'invalid-credential')),
      'That email or password is not correct.',
    );
  });

  test('never shows technical details', () async {
    for (final error in [
      FirebaseAuthException(code: 'internal-error', message: 'secret'),
      Exception('secret'),
    ]) {
      expect(
        await messageFor(error),
        'Something went wrong. Please try again.',
      );
    }
  });
}
