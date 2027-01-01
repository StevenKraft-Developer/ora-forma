import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

enum AccountDeletionFailure {
  wrongPassword,
  tooManyAttempts,
  offline,
  ownsGroups,
  unknown,
}

class AccountDeletionException implements Exception {
  const AccountDeletionException(this.failure);

  final AccountDeletionFailure failure;
}

abstract interface class AccountService {
  /// Confirms [password], then permanently deletes the signed-in account.
  ///
  /// Throws an [AccountDeletionException] if the account was not deleted.
  Future<void> deleteAccount({required String password});
}

class FirebaseAccountService implements AccountService {
  FirebaseAccountService({FirebaseAuth? auth, FirebaseFunctions? functions})
    : _auth = auth ?? FirebaseAuth.instance,
      _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseAuth _auth;
  final FirebaseFunctions _functions;

  @override
  Future<void> deleteAccount({required String password}) async {
    final user = _auth.currentUser;
    final email = user?.email;

    if (user == null || email == null) {
      throw const AccountDeletionException(AccountDeletionFailure.unknown);
    }

    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: email, password: password),
      );
      // The server checks when this token says the user last signed in.
      await user.getIdToken(true);
      await _functions.httpsCallable('deleteAccount').call<dynamic>();
    } on FirebaseAuthException catch (error) {
      throw AccountDeletionException(switch (error.code) {
        'wrong-password' ||
        'invalid-credential' => AccountDeletionFailure.wrongPassword,
        'too-many-requests' => AccountDeletionFailure.tooManyAttempts,
        'network-request-failed' => AccountDeletionFailure.offline,
        _ => AccountDeletionFailure.unknown,
      });
    } on FirebaseFunctionsException catch (error) {
      throw AccountDeletionException(switch (error.code) {
        'failed-precondition' => AccountDeletionFailure.ownsGroups,
        'unavailable' => AccountDeletionFailure.offline,
        _ => AccountDeletionFailure.unknown,
      });
    }

    await _auth.signOut();
  }
}
