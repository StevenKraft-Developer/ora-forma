import 'dart:async';

import 'package:catholic_habits/providers/auth_provider.dart';
import 'package:catholic_habits/providers/user_profile_provider.dart';
import 'package:catholic_habits/screens/profile/profile_details_screen.dart';
import 'package:catholic_habits/services/user_profile_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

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

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;

  @override
  get user => null;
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

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(
            value: _FakeAuthProvider(),
          ),
          ChangeNotifierProvider<UserProfileProvider>.value(value: provider),
        ],
        child: const MaterialApp(home: ProfileDetailsScreen()),
      ),
    );
    await tester.pump();
  }

  Finder nameField() => find.byType(TextFormField).first;
  Finder saveButton() => find.byType(ElevatedButton);

  bool saveEnabled(WidgetTester tester) =>
      tester.widget<ElevatedButton>(saveButton()).onPressed != null;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    service = _ControlledService(firestore);
    provider = UserProfileProvider(profileService: service);
    await seed('user-a', 'Original A');
    await seed('user-b', 'Original B');
  });

  tearDown(() => provider.dispose());

  testWidgets('shows the real name and a read-only email', (tester) async {
    await tester.runAsync(() => provider.loadProfile('user-a'));
    await pumpScreen(tester);

    expect(find.text('Original A'), findsOneWidget);
    expect(find.text('user-a@example.com'), findsOneWidget);
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField).last).enabled,
      isFalse,
    );
    expect(saveEnabled(tester), isFalse);
  });

  testWidgets('saves a trimmed name and confirms it', (tester) async {
    await tester.runAsync(() => provider.loadProfile('user-a'));
    await pumpScreen(tester);

    await tester.enterText(nameField(), '  New Name  ');
    await tester.pump();
    expect(saveEnabled(tester), isTrue);

    await tester.tap(saveButton());
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(provider.profile!.displayName, 'New Name');
    expect(find.text('Display name updated.'), findsOneWidget);

    final stored = await tester.runAsync(
      () => firestore.collection('users').doc('user-a').get(),
    );
    expect(stored!.data()!['displayName'], 'New Name');
  });

  testWidgets('blank name shows validation and does not save', (tester) async {
    await tester.runAsync(() => provider.loadProfile('user-a'));
    await pumpScreen(tester);

    await tester.enterText(nameField(), '   ');
    await tester.pump();
    await tester.tap(saveButton());
    await tester.pump();

    expect(find.text('Enter your display name.'), findsOneWidget);
    expect(provider.profile!.displayName, 'Original A');
    expect(provider.isSaving, isFalse);
  });

  testWidgets('limits the name field to 80 characters', (tester) async {
    await tester.runAsync(() => provider.loadProfile('user-a'));
    await pumpScreen(tester);

    await tester.enterText(nameField(), 'x' * 100);
    await tester.pump();

    final controller = tester
        .widget<EditableText>(find.byType(EditableText).first)
        .controller;
    expect(controller.text.length, 80);
  });

  testWidgets('shows a saving state and blocks edits while saving', (
    tester,
  ) async {
    await tester.runAsync(() => provider.loadProfile('user-a'));
    await pumpScreen(tester);
    service.gate = Completer<void>();

    await tester.enterText(nameField(), 'New Name');
    await tester.pump();
    await tester.tap(saveButton());
    await tester.pump();

    expect(provider.isSaving, isTrue);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(saveEnabled(tester), isFalse);

    service.gate!.complete();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(provider.isSaving, isFalse);
    expect(provider.profile!.displayName, 'New Name');
  });

  testWidgets('failed save shows an error and keeps the old name', (
    tester,
  ) async {
    await tester.runAsync(() => provider.loadProfile('user-a'));
    await pumpScreen(tester);
    service.failWith = Exception('network');

    await tester.enterText(nameField(), 'New Name');
    await tester.pump();
    await tester.tap(saveButton());
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not update your name. Please try again.'),
      findsOneWidget,
    );
    expect(provider.profile!.displayName, 'Original A');
    expect(saveEnabled(tester), isTrue);
  });

  testWidgets('switching accounts shows the new account details', (
    tester,
  ) async {
    await tester.runAsync(() => provider.loadProfile('user-a'));
    await pumpScreen(tester);
    expect(find.text('Original A'), findsOneWidget);

    await tester.runAsync(() => provider.loadProfile('user-b'));
    await tester.pumpAndSettle();

    expect(find.text('Original B'), findsOneWidget);
    expect(find.text('user-b@example.com'), findsOneWidget);
    expect(find.text('Original A'), findsNothing);
  });
}
