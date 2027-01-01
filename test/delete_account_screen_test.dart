import 'dart:async';

import 'package:catholic_habits/models/app_user.dart';
import 'package:catholic_habits/models/group.dart';
import 'package:catholic_habits/providers/auth_provider.dart';
import 'package:catholic_habits/providers/group_provider.dart';
import 'package:catholic_habits/screens/profile/delete_account_screen.dart';
import 'package:catholic_habits/services/account_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Accounts implements AccountService {
  final passwords = <String>[];
  AccountDeletionFailure? failure;
  Completer<void>? gate;

  @override
  Future<void> deleteAccount({required String password}) async {
    passwords.add(password);
    await gate?.future;

    final failure = this.failure;
    if (failure != null) throw AccountDeletionException(failure);
  }
}

class _Auth extends ChangeNotifier implements AuthProvider {
  @override
  AppUser? get user => const AppUser(uid: 'me', email: 'me@example.com');

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnsupportedError('Unexpected call: ${invocation.memberName}');
  }
}

class _Groups extends ChangeNotifier implements GroupProvider {
  @override
  List<Group> groups = [];

  int refreshes = 0;

  @override
  Future<void> refresh() async => refreshes++;

  void add(GroupRole role) {
    groups = [
      ...groups,
      Group(
        id: role.name,
        name: 'Group ${role.name}',
        description: '',
        ownerUid: 'someone',
        role: role,
      ),
    ];
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnsupportedError('Unexpected call: ${invocation.memberName}');
  }
}

void main() {
  late _Accounts accounts;
  late _Groups groups;

  final password = find.byKey(const ValueKey('delete-account-password'));
  final confirm = find.byKey(const ValueKey('confirm-delete-account'));

  Future<void> open(WidgetTester tester) async {
    accounts = _Accounts();
    groups = _Groups();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AccountService>.value(value: accounts),
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth()),
          ChangeNotifierProvider<GroupProvider>(create: (_) => groups),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DeleteAccountScreen(),
                  ),
                ),
                child: const Text('First screen'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('First screen'));
    await tester.pumpAndSettle();
  }

  testWidgets('needs a password, then returns to the first screen', (
    tester,
  ) async {
    await open(tester);
    groups.add(GroupRole.member);
    await tester.pump();
    expect(find.textContaining('me@example.com'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await tester.enterText(password, ' secret ');
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    // Spaces can be part of a password.
    expect(accounts.passwords, [' secret ']);
    expect(find.text('First screen'), findsOneWidget);
    expect(find.text('Your account was deleted.'), findsOneWidget);
  });

  testWidgets('owners must deal with their groups first', (tester) async {
    await open(tester);
    groups
      ..add(GroupRole.owner)
      ..add(GroupRole.member);
    await tester.pump();

    expect(find.text('• Group owner'), findsOneWidget);
    expect(find.text('• Group member'), findsNothing);
    expect(confirm, findsNothing);
  });

  for (final (failure, message) in [
    (AccountDeletionFailure.wrongPassword, 'not correct'),
    (AccountDeletionFailure.tooManyAttempts, 'Too many attempts'),
    (AccountDeletionFailure.offline, 'internet connection'),
    (AccountDeletionFailure.ownsGroups, 'still own a group'),
    (AccountDeletionFailure.unknown, 'could not be deleted'),
  ]) {
    testWidgets('${failure.name} is explained and can be retried', (
      tester,
    ) async {
      await open(tester);
      accounts.failure = failure;
      await tester.enterText(password, 'secret');
      await tester.pump();
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(find.textContaining(message), findsOneWidget);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      expect(
        groups.refreshes,
        failure == AccountDeletionFailure.ownsGroups ? 1 : 0,
      );
    });
  }

  testWidgets('cannot be submitted twice or left while deleting', (
    tester,
  ) async {
    await open(tester);
    accounts.gate = Completer();
    await tester.enterText(password, 'secret');
    await tester.pump();
    await tester.tap(confirm);
    await tester.pump();

    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(confirm, findsOneWidget);

    accounts.gate!.complete();
    await tester.pumpAndSettle();
    expect(accounts.passwords, hasLength(1));
  });
}
