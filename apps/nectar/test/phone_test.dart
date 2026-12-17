import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/state/sync_api.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

const phone = Size(390, 844);

/// A sync server in memory, speaking the same API as the real one.
class FakeServer {
  final List<SealedOp> log = [];
  final Set<String> setupCodes = {'GOOD-CODE'};
  final Set<String> invites = {};
  final Map<String, String> devices = {};
  var _n = 0;
}

class FakeApi extends SyncApi {
  FakeApi(this.fake, String server, String? token)
    : super(server, token: token);
  final FakeServer fake;

  @override
  Future<bool> hasBook() async => fake.devices.isNotEmpty;
  @override
  Future<String> setup(String code, String deviceName) async {
    if (!fake.setupCodes.remove(code)) {
      throw SyncError('That setup code is wrong, used or expired.');
    }
    return _add(deviceName);
  }

  String _add(String name) {
    final t = 'token${fake._n++}';
    fake.devices[t] = name;
    return t;
  }

  @override
  Future<String> invite() async {
    final i = 'invite${fake._n++}';
    fake.invites.add(i);
    return i;
  }

  @override
  Future<String> join(String invite, String deviceName) async {
    if (!fake.invites.remove(invite)) {
      throw SyncError('That join code is used or expired. Make a new one.');
    }
    return _add(deviceName);
  }

  @override
  Future<void> push(List<SealedOp> ops) async {
    for (final o in ops) {
      if (fake.log.any((x) => x.id == o.id)) continue;
      fake.log.add(SealedOp(id: o.id, blob: o.blob, seq: fake.log.length + 1));
    }
  }

  @override
  Future<PullPage> pull(int sinceSeq) async {
    final rest = fake.log.where((o) => o.seq! > sinceSeq).toList();
    return PullPage(rest, rest.isEmpty ? sinceSeq : rest.last.seq!);
  }
}

void main() {
  testWidgets('a narrow window gets the phone layout', (tester) async {
    await startApp(tester, book: sampleBook(), size: phone);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byKey(const Key('addButton')), findsOneWidget);
    expect(find.text('₹48,000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone: every tab and More page draws cleanly', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook(), size: phone);
    for (final label in ['Ledger', 'Cards', 'Dues', 'Home']) {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: label);
    }
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    for (final key in ['more-accounts', 'more-review', 'more-settings']) {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: key);
      await tester.tap(find.widgetWithText(TextButton, 'More'));
      await tester.pumpAndSettle();
    }
    expect(state.page, Section.settings);
  });

  testWidgets('phone: type an entry, confirm full screen, save', (
    tester,
  ) async {
    final (_, store) = await startApp(tester, book: sampleBook(), size: phone);
    await tester.enterText(
      find.byKey(const Key('phoneQuickAdd')),
      'petrol 450 on octane',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Fuel'), findsOneWidget);
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();
    expect(store.book!.txns.last.amount, rupeesToPaise(450));
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone: tapping a ledger entry opens it to edit', (tester) async {
    await startApp(tester, book: sampleBook(), size: phone);
    await tester.tap(find.text('Ledger').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Petrol i20'));
    await tester.pumpAndSettle();
    expect(find.text('Edit entry'), findsOneWidget);
    expect(find.byTooltip('Delete'), findsOneWidget);
  });

  testWidgets('a widget button opens quick add', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook(), size: phone);
    state.requestAdd(voice: false); // as nectar://add?voice=0
    await tester.pumpAndSettle();
    expect(find.text('New entry'), findsOneWidget);
  });

  testWidgets('set up sync, save the key, add a phone, join', (tester) async {
    final fake = FakeServer();
    SyncApi api(String s, String? t) => FakeApi(fake, s, t);
    final (mac, _) = await startApp(tester, book: sampleBook(), api: api);
    mac.go(Section.settings);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('setUpSync')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('setupCode')), 'WRONG');
    await tester.tap(find.byKey(const Key('connect')));
    await tester.pumpAndSettle();
    expect(
      find.text('That setup code is wrong, used or expired.'),
      findsOneWidget,
    );

    await tester.enterText(find.byKey(const Key('setupCode')), 'GOOD-CODE');
    await tester.tap(find.byKey(const Key('connect')));
    await tester.pumpAndSettle();
    expect(find.text('Save your recovery key now'), findsOneWidget);
    expect(find.text(mac.recoveryKey!), findsOneWidget);
    await tester.tap(find.text('I’ve saved it'));
    await tester.pumpAndSettle();
    expect(mac.isSyncSetUp, isTrue);
    expect(mac.pendingChanges, 0);
    expect(fake.log, isNotEmpty);

    await tester.tap(find.byKey(const Key('addDevice')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('joinQr')), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // The phone joins with a code, from its first-run screen.
    final code = await mac.makeJoinCode();
    final (ph, store) = await startApp(tester, size: phone, api: api);
    expect(find.text('Welcome to Nectar'), findsOneWidget);
    await tester.tap(find.byKey(const Key('joinFromMac')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('joinCode')), code);
    await tester.tap(find.byKey(const Key('joinNow')));
    await tester.pumpAndSettle();
    expect(ph.book!.txns, hasLength(6));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(store.sync!.isSetUp, isTrue);
    expect(find.text('₹48,000'), findsOneWidget);

    // A used code can't be used again.
    final again = ph.joinWithCode(code);
    await expectLater(again, throwsA(isA<SyncError>()));
  });

  testWidgets('lock: a phone without a screen lock isn’t stuck', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook(), size: phone);
    await state.setPref('lock', true);
    state.lockNow();
    // It asks once Nectar has stayed in front a moment.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // The platform check finishes outside the test's fake clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(state.autoAsked, isTrue);
    // No fingerprint or PIN set up in the test device: it opens.
    expect(state.locked, isFalse);
    expect(find.byType(NavigationBar), findsOneWidget);
  });
}
