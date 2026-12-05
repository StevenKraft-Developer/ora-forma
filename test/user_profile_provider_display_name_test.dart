import 'dart:async';

import 'package:catholic_habits/providers/user_profile_provider.dart';
import 'package:catholic_habits/services/user_profile_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

class _ControlledService extends UserProfileService {
  _ControlledService(FirebaseFirestore firestore) : super(firestore: firestore);

  Completer<void>? gate;
  Object? failWith;

  @override
  Future<void> updateDisplayName({
    required String uid,
    required String displayName,
  }) async {
    await gate?.future;
    if (failWith != null) throw failWith!;
    return super.updateDisplayName(uid: uid, displayName: displayName);
  }
}

void main() {
  late FakeFirebaseFirestore firestore;
  late _ControlledService service;
  late UserProfileProvider provider;

  Future<void> seed(String uid, String name) {
    return firestore.collection('users').doc(uid).set({
      'email': '$uid@example.com',
      'displayName': name,
      'onboardingComplete': true,
      'groupIds': ['group-1'],
    });
  }

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    service = _ControlledService(firestore);
    provider = UserProfileProvider(profileService: service);
    await seed('user-a', 'Original A');
    await seed('user-b', 'Original B');
  });

  tearDown(() => provider.dispose());

  test('saves a trimmed name and preserves other profile fields', () async {
    await provider.loadProfile('user-a');

    await provider.updateDisplayName('  New Name  ');

    final profile = provider.profile!;
    expect(profile.displayName, 'New Name');
    expect(profile.email, 'user-a@example.com');
    expect(profile.onboardingComplete, isTrue);
    expect(profile.groupIds, ['group-1']);
    expect(provider.isSaving, isFalse);

    final stored = await firestore.collection('users').doc('user-a').get();
    expect(stored.data()!['displayName'], 'New Name');
  });

  test('failed save keeps the old name and rethrows', () async {
    await provider.loadProfile('user-a');
    service.failWith = Exception('network');

    await expectLater(provider.updateDisplayName('New Name'), throwsException);

    expect(provider.profile!.displayName, 'Original A');
    expect(provider.isSaving, isFalse);
  });

  test('throws when no profile is loaded', () async {
    await expectLater(provider.updateDisplayName('New Name'), throwsStateError);
  });

  test('rejects a second save while one is in progress', () async {
    await provider.loadProfile('user-a');
    service.gate = Completer<void>();

    final first = provider.updateDisplayName('First');

    await expectLater(provider.updateDisplayName('Second'), throwsStateError);

    service.gate!.complete();
    await first;

    expect(provider.profile!.displayName, 'First');
  });

  test('a save finishing after an account switch is discarded', () async {
    await provider.loadProfile('user-a');
    service.gate = Completer<void>();

    final pending = provider.updateDisplayName('Late Name');

    await provider.loadProfile('user-b');
    service.gate!.complete();
    await pending;

    expect(provider.profile!.uid, 'user-b');
    expect(provider.profile!.displayName, 'Original B');
    expect(provider.isSaving, isFalse);
  });

  test('sign-out during a save clears state', () async {
    await provider.loadProfile('user-a');
    service.gate = Completer<void>();

    final pending = provider.updateDisplayName('Late Name');

    provider.clear();
    service.gate!.complete();
    await pending;

    expect(provider.profile, isNull);
    expect(provider.isSaving, isFalse);
  });
}
