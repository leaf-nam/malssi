import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upgrader/upgrader.dart';

import 'package:malssi/core/widgets/update_gate.dart';

class _TestUpgrader extends StartupUpgrader {
  _TestUpgrader(this.available);
  final bool? available;

  @override
  Future<bool> initialize() async {
    if (available == null) return false;
    updateState(state.copyWith(versionInfo: UpgraderVersionInfo()));
    return true;
  }

  @override
  String appName() => '말씨';

  @override
  bool isUpdateAvailable() => available == true;
}

void main() {
  group('MalssiUpgraderMessages (#192)', () {
    MalssiUpgraderMessages messages() => MalssiUpgraderMessages();

    test('shows Korean copy', () {
      expect(messages().message(UpgraderMessage.title), '업데이트 안내');
      expect(messages().message(UpgraderMessage.buttonTitleUpdate), '지금 업데이트');
      expect(messages().message(UpgraderMessage.buttonTitleLater), '나중에');
      expect(messages().message(UpgraderMessage.buttonTitleIgnore), '무시하기');
      expect(messages().message(UpgraderMessage.body), contains('새 버전이 있어요'));
    });
  });

  group('UpdateGate (#192)', () {
    late GoRouter router;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      router = GoRouter(
        initialLocation: '/landing',
        routes: [
          for (final path in ['/landing', '/onboarding', '/', '/settings'])
            GoRoute(path: path, builder: (_, _) => Text(path)),
        ],
      );
    });
    tearDown(() => router.dispose());

    testWidgets('disabled passes the child through', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: UpdateGate(
            router: router,
            enabled: false,
            child: const Text('본문'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('본문'), findsOneWidget);
      expect(find.byType(UpgradeAlert), findsNothing);
    });

    for (final available in [true, false, null]) {
      testWidgets('startup update available=$available', (tester) async {
        final upgrader = _TestUpgrader(available);
        await tester.pumpWidget(
          MaterialApp.router(
            routerConfig: router,
            builder: (_, child) =>
                UpdateGate(router: router, upgrader: upgrader, child: child!),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(UpgradeAlert), findsNothing);
        router.go('/onboarding');
        await tester.pumpAndSettle();
        expect(find.byType(UpgradeAlert), findsNothing);
        router.go('/');
        await tester.pumpAndSettle();
        expect(
          find.text('업데이트 안내'),
          available == true ? findsOneWidget : findsNothing,
        );
        if (available == true) {
          expect(find.text('지금 업데이트'), findsOneWidget);
          await tester.tap(find.text('나중에'));
          await tester.pumpAndSettle();
        }
        router.go('/settings');
        await tester.pumpAndSettle();
        expect(find.text('/settings'), findsOneWidget);
        expect(find.text('업데이트 안내'), findsNothing);
      });
    }
  });
}
