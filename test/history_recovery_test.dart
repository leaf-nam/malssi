import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:malssi/core/services/local_store.dart';
import 'package:malssi/features/archive/data/fruit_repository.dart';
import 'package:malssi/features/archive/providers/archive_providers.dart';
import 'package:malssi/features/seed/data/seed_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('an unknown schema is never overwritten', () async {
    SharedPreferences.setMockInitialValues({
      'historySchemaVersion': 2,
      'seeds': '[]',
    });
    final repo = InMemorySeedRepository(store: await PrefsLocalStore.create());
    await repo.load();
    await repo.getTodaySeed();
    expect((await SharedPreferences.getInstance()).getString('seeds'), '[]');
  });

  test(
    'one broken row does not erase 50 seeds or replace damaged source',
    () async {
      final raw = jsonEncode([
        for (var i = 1; i <= 50; i++)
          {
            'id': 'seed-$i',
            'dateKey': '2026-09-01',
            if (i > 1) 'createdAt': '2026-09-01T12:00:00',
          },
        {'id': 7},
        false,
      ]);
      SharedPreferences.setMockInitialValues({'seeds': raw});
      final store = await PrefsLocalStore.create();
      final repo = InMemorySeedRepository(store: store);
      await repo.load();
      final seeds = await repo.getSeedsStream().first;
      expect(seeds, hasLength(50));
      expect(seeds.first.createdAt, DateTime(2026, 9));
      expect(seeds.last.createdAt.hour, 12);
      await repo.getTodaySeed();
      expect((await SharedPreferences.getInstance()).getString('seeds'), raw);
      final restart = InMemorySeedRepository(store: store);
      await restart.load();
      expect(await restart.getSeedsStream().first, hasLength(51));
    },
  );

  for (final raw in ['{broken', '{}', '[42]']) {
    test(
      'failed load preserves memory and blocks seed writes for $raw',
      () async {
        SharedPreferences.setMockInitialValues({'seeds': '[{"id":"old"}]'});
        final prefs = await SharedPreferences.getInstance();
        final repo = InMemorySeedRepository(store: PrefsLocalStore(prefs));
        await repo.load();
        await prefs.setString('seeds', raw);
        await repo.load();
        await repo.getTodaySeed();
        expect((await repo.getSeedsStream().first).first.id, 'old');
        expect(prefs.getString('seeds'), raw);
        expect(prefs.containsKey('seedsBackup'), isFalse);
      },
    );
  }

  test(
    'backup recovers fruit and later edits survive another restart',
    () async {
      SharedPreferences.setMockInitialValues({
        'fruits': '{bad',
        'fruitsBackup': '[{"id":"a","seedId":"2026-02-02","fidelityScore":3}]',
      });
      final store = await PrefsLocalStore.create();
      final repo = InMemoryFruitRepository(store: store);
      await repo.load();
      final old = (await repo.getFruits()).single;
      expect(old.reviewedAt, isNull);
      expect(old.harvestedAt, DateTime(2026, 2, 2));
      await Future.wait([
        for (var score = 1; score <= 5; score++)
          repo.updateReview(fruitId: 'a', memo: '', fidelityScore: score),
      ]);
      final restored = InMemoryFruitRepository(store: store);
      await restored.load();
      expect((await restored.getFruits()).single.fidelityScore, 5);
      expect(
        (await SharedPreferences.getInstance()).getString('fruits'),
        '{bad',
      );
    },
  );

  test(
    'review counts include memo-only fruit, averages use rated fruit',
    () async {
      SharedPreferences.setMockInitialValues({
        'fruits': jsonEncode([
          {'id': 'a', 'theme': 'red', 'fidelityScore': 4},
          {'id': 'b', 'theme': 'red', 'fidelityScore': 3},
          {'id': 'c', 'theme': 'blue', 'fidelityScore': 5},
          {'id': 'd', 'memo': 'ok'},
          {'id': 'e', 'memo': 42},
        ]),
      });
      final repo = InMemoryFruitRepository(
        store: await PrefsLocalStore.create(),
      );
      await repo.load();
      final archive = ArchiveProvider(fruitRepository: repo);
      await archive.load();
      expect(archive.reviewStats(), (count: 4, average: 4.0));
      expect(archive.reviewStats(theme: 'red'), (count: 2, average: 3.5));
      expect(archive.reviewStats(theme: 'green'), (count: 0, average: null));
    },
  );
}
