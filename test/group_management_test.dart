import 'dart:async';

import 'package:catholic_habits/group_screen.dart';
import 'package:catholic_habits/models/app_user.dart';
import 'package:catholic_habits/models/group.dart';
import 'package:catholic_habits/models/group_member.dart';
import 'package:catholic_habits/providers/auth_provider.dart';
import 'package:catholic_habits/providers/group_provider.dart';
import 'package:catholic_habits/services/group_admin_service.dart';
import 'package:catholic_habits/services/group_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// A small in-memory backend for the group "Friday".
class _Backend implements GroupService, GroupAdminService {
  _Backend({required this.role});

  GroupRole? role;
  bool fail = false;
  int loads = 0;
  Completer<void>? loadGate;
  final calls = <String>[];

  late final members = [
    GroupMember(uid: 'me', name: 'Peter', role: role!),
    const GroupMember(uid: 'andrew', name: 'Andrew', role: GroupRole.member),
    const GroupMember(uid: 'unnamed', name: '', role: GroupRole.member),
  ];

  @override
  Future<List<Group>> loadGroups(String uid) async {
    loads++;
    await loadGate?.future;
    final role = this.role;

    return [
      if (role != null)
        Group(
          id: 'friday',
          name: 'Friday',
          description: '',
          ownerUid: 'owner',
          role: role,
        ),
    ];
  }

  void _record(String call) {
    if (fail) throw StateError('refused');
    calls.add(call);
  }

  @override
  Future<List<GroupMember>> listMembers({required String groupId}) async {
    if (fail) throw StateError('refused');
    return List.of(members);
  }

  @override
  Future<void> removeMember({
    required String groupId,
    required String memberUid,
  }) async {
    _record('remove $memberUid');
    members.removeWhere((member) => member.uid == memberUid);
  }

  @override
  Future<void> transferOwnership({
    required String groupId,
    required String memberUid,
  }) async {
    _record('transfer $memberUid');
    role = GroupRole.member;
  }

  @override
  Future<void> deleteGroup({
    required String groupId,
    required String groupName,
  }) async {
    _record('delete $groupName');
    role = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnsupportedError('Unexpected call: ${invocation.memberName}');
  }
}

class _Auth extends ChangeNotifier implements AuthProvider {
  @override
  AppUser? get user => const AppUser(uid: 'me', email: 'me@example.com');

  @override
  int sessionVersion = 1;

  @override
  bool get isLoading => false;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnsupportedError('Unexpected call: ${invocation.memberName}');
  }
}

void main() {
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  group('Membership changes', () {
    late _Backend backend;
    late StreamController<void> changes;
    late GroupProvider provider;

    setUp(() async {
      backend = _Backend(role: GroupRole.member);
      changes = StreamController<void>();
      provider = GroupProvider(backend, watchChanges: (_) => changes.stream);
      provider.syncAccount(uid: 'me');
      await settle();
    });

    tearDown(() => provider.dispose());

    test('a removed member loses the group without refreshing', () async {
      expect(provider.groups, hasLength(1));

      backend.role = null;
      changes.add(null);
      await settle();

      expect(provider.groups, isEmpty);
    });

    test('a change during a load triggers one more load', () async {
      backend.loadGate = Completer();
      unawaited(provider.refresh());
      changes
        ..add(null)
        ..add(null);
      await settle();
      expect(backend.loads, 2);

      backend.loadGate!.complete();
      await settle();
      expect(backend.loads, 3);
      expect(provider.isLoading, isFalse);
    });

    test('signing out stops watching', () async {
      provider.syncAccount(uid: null);
      await settle();

      expect(changes.hasListener, isFalse);
    });
  });

  group('Group screen', () {
    late _Backend backend;
    late _Auth auth;

    Future<void> mount(WidgetTester tester, GroupRole role) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      backend = _Backend(role: role);
      auth = _Auth();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>(create: (_) => auth),
            Provider<GroupAdminService>.value(value: backend),
            ChangeNotifierProvider(
              create: (_) => GroupProvider(backend)..syncAccount(uid: 'me'),
            ),
          ],
          child: const MaterialApp(home: GroupScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> chooseForAndrew(WidgetTester tester, String action) async {
      await tester.tap(find.byTooltip('Actions for Andrew'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    final confirm = find.byKey(const ValueKey('confirm-member-change'));

    testWidgets('members see names but no owner controls', (tester) async {
      await mount(tester, GroupRole.member);

      expect(find.text('Members (3)'), findsOneWidget);
      expect(find.text('Andrew'), findsOneWidget);
      expect(find.text('Name not set'), findsOneWidget);
      expect(find.text('You'), findsOneWidget);
      expect(find.byTooltip('Actions for Andrew'), findsNothing);
      expect(find.byKey(const ValueKey('delete-group')), findsNothing);
    });

    testWidgets('owner removes a member after confirming', (tester) async {
      await mount(tester, GroupRole.owner);
      expect(find.byTooltip('Actions for Peter'), findsNothing);

      await chooseForAndrew(tester, 'Remove from group');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(backend.calls, isEmpty);

      await chooseForAndrew(tester, 'Remove from group');
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(backend.calls, ['remove andrew']);
      expect(find.text('Members (2)'), findsOneWidget);
      expect(find.text('Andrew was removed.'), findsOneWidget);
    });

    testWidgets('owner hands over the group', (tester) async {
      await mount(tester, GroupRole.owner);

      await chooseForAndrew(tester, 'Make owner');
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(backend.calls, ['transfer andrew']);
      expect(find.text('Your role: Member'), findsOneWidget);
      expect(find.byKey(const ValueKey('delete-group')), findsNothing);
    });

    testWidgets('deleting requires the exact group name', (tester) async {
      await mount(tester, GroupRole.owner);
      await tester.tap(find.byKey(const ValueKey('delete-group')));
      await tester.pumpAndSettle();

      final name = find.byKey(const ValueKey('delete-group-name'));
      final delete = find.byKey(const ValueKey('confirm-delete-group'));

      for (final wrong in ['', 'friday', 'Frida']) {
        await tester.enterText(name, wrong);
        await tester.pump();
        expect(tester.widget<FilledButton>(delete).onPressed, isNull);
      }

      await tester.enterText(name, 'Friday ');
      await tester.pump();
      await tester.tap(delete);
      await tester.pumpAndSettle();

      expect(backend.calls, ['delete Friday']);
      expect(find.text('No groups yet'), findsOneWidget);
    });

    testWidgets('a failed change is reported', (tester) async {
      await mount(tester, GroupRole.owner);
      backend.fail = true;

      await chooseForAndrew(tester, 'Remove from group');
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(find.textContaining('could not be removed'), findsOneWidget);
    });

    testWidgets('an account change during a dialog cancels it', (tester) async {
      await mount(tester, GroupRole.owner);
      await chooseForAndrew(tester, 'Remove from group');

      auth.sessionVersion++;
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(backend.calls, isEmpty);
    });
  });
}
