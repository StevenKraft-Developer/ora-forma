import 'package:catholic_habits/services/user_profile_service.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late UserProfileService service;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    service = UserProfileService(firestore: firestore);
  });

  Future<void> seedProfile(String uid) async {
    await firestore.collection('users').doc(uid).set({
      'email': '$uid@example.com',
      'displayName': 'Original Name',
      'onboardingComplete': true,
      'groupIds': ['group-1'],
      'extraField': 'preserve this too',
    });
  }

  group('UserProfileService.updateDisplayName', () {
    test('updates only displayName and trims surrounding spaces', () async {
      await seedProfile('user-a');

      final reference = firestore.collection('users').doc('user-a');
      final original = (await reference.get()).data()!;

      await service.updateDisplayName(
        uid: 'user-a',
        displayName: '  Updated Name  ',
      );

      expect((await reference.get()).data(), {
        ...original,
        'displayName': 'Updated Name',
      });
    });

    test('does not change another account', () async {
      await seedProfile('user-a');
      await seedProfile('user-b');

      final otherReference = firestore.collection('users').doc('user-b');
      final originalOther = (await otherReference.get()).data()!;

      await service.updateDisplayName(
        uid: 'user-a',
        displayName: 'Updated Name',
      );

      expect((await otherReference.get()).data(), originalOther);
    });

    test('rejects blank names without modifying the profile', () async {
      await seedProfile('user-a');

      final reference = firestore.collection('users').doc('user-a');
      final original = (await reference.get()).data()!;

      for (final name in ['', '   ', '\n\t']) {
        await expectLater(
          service.updateDisplayName(uid: 'user-a', displayName: name),
          throwsArgumentError,
        );
      }

      expect((await reference.get()).data(), original);
    });

    test('accepts a name at the length limit', () async {
      await seedProfile('user-a');
      final name = List.filled(80, 'a').join();

      await service.updateDisplayName(uid: 'user-a', displayName: name);

      final saved = await firestore.collection('users').doc('user-a').get();

      expect(saved.data()!['displayName'], name);
    });

    test('rejects names above the length limit', () async {
      await seedProfile('user-a');

      await expectLater(
        service.updateDisplayName(
          uid: 'user-a',
          displayName: List.filled(81, 'a').join(),
        ),
        throwsArgumentError,
      );

      final saved = await firestore.collection('users').doc('user-a').get();

      expect(saved.data()!['displayName'], 'Original Name');
    });

    test('rejects invalid user IDs', () async {
      for (final uid in ['', 'users/user-a']) {
        await expectLater(
          service.updateDisplayName(uid: uid, displayName: 'Updated Name'),
          throwsArgumentError,
        );
      }
    });

    test('fails rather than creating a missing profile', () async {
      await expectLater(
        service.updateDisplayName(
          uid: 'missing-user',
          displayName: 'Updated Name',
        ),
        throwsA(isA<Exception>()),
      );

      final saved = await firestore
          .collection('users')
          .doc('missing-user')
          .get();

      expect(saved.exists, isFalse);
    });
  });
}
