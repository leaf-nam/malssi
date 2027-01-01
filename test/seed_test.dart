import 'package:malssi/features/seed/domain/fertilizer_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:malssi/core/constants/seed_themes.dart';
import 'package:malssi/core/services/debug_clock.dart';
import 'package:malssi/core/services/debug_ui.dart';
import 'package:malssi/core/services/store_review_service.dart';
import 'package:malssi/core/theme/app_theme.dart';
import 'package:malssi/core/widgets/word_wrap.dart';
import 'package:malssi/core/widgets/bottom_nav.dart';
import 'package:malssi/features/archive/data/fruit_repository.dart';
import 'package:malssi/features/archive/presentation/fruit_rain.dart';
import 'package:malssi/features/home/data/quote_repository.dart';
import 'package:malssi/features/quote.dart';
import 'package:malssi/features/seed/data/seed_repository.dart';
import 'package:malssi/features/seed/domain/seed.dart';
import 'package:malssi/features/seed/presentation/seed_screen.dart';
import 'package:malssi/features/seed/providers/seed_providers.dart';

SeedProvider _buildProvider(
    {DateTime Function()? clock,
    String Function()? themePicker,
    ScheduleCompleteNotification? onSeedPlanted,
    CancelCompleteNotification? onSeedCompleted,
    ScheduleReminderNotification? onReminderDue,
    Future<String> Function()? seedTimeLoader}) {
  final seedRepository =
      InMemorySeedRepository(clock: clock, themePicker: themePicker);
  return SeedProvider(
    seedRepository: seedRepository,
    quoteRepository: InMemoryQuoteRepository(),
    fruitRepository: InMemoryFruitRepository(clock: clock),
    onSeedPlanted: onSeedPlanted,
    onSeedCompleted: onSeedCompleted,
    onReminderDue: onReminderDue,
    seedTimeLoader: seedTimeLoader,
  );
}

Widget _wrap(SeedProvider provider, {DebugUiProvider? debugUi}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: provider),
      ChangeNotifierProvider.value(value: debugUi ?? DebugUiProvider()),
    ],
    child: const MaterialApp(home: SeedScreen()),
  );
}

/// Firestore `Timestamp` 흉내. `fromMap`은 `createdAt.toDate()`를 호출하므로
/// 테스트에서도 같은 형태를 넘긴다 (실제 Firestore에서는 SDK가 변환).
class _FakeTimestamp {
  _FakeTimestamp(this._date);
  final DateTime _date;
  DateTime toDate() => _date;
}

/// #153: 스토어 리뷰 실호출 방지용 기록 fake.
/// (`shared_preferences`·`in_app_review` 채널은 테스트에서 응답하지 않아
/// 실인스턴스 호출 시 future가 끝나지 않는다.)
class _RecordingReviewStore implements ReviewRequestStore {
  var count = 0;

  @override
  Future<int> loadCount() async => count;

  @override
  Future<void> saveCount(int value) async {
    count = value;
  }
}

class _RecordingReviewGateway implements ReviewGateway {
  var requests = 0;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> request() async {
    requests++;
  }
}

void main() {
  late _RecordingReviewStore reviewStore;
  late _RecordingReviewGateway reviewGateway;
  // 공용 시계는 테스트 간에 새지 않게 매번 되돌린다 (#115).
  tearDown(DebugClock.reset);
  // 스토어 리뷰는 기록 fake으로 격리한다 (#153).
  tearDown(() {
    StoreReviewService.instance = StoreReviewService();
  });
  // 마감 규칙(#147) 탓에 실제 시각에 의존하면 오후에 깨지므로,
  // 공용 시계를 오전으로 고정한다. 개별 테스트의 shift는 누적된다.
  setUp(() {
    DebugClock.shift(DateTime(2026, 9, 4, 8).difference(DateTime.now()));
    // #154: 흔들림 정지 + 진입 캐시 초기화 (테스트 격리).
    GrowthStageImage.debugStill = true;
    GrowthStageImage.debugReset();
    // #153: 스토어 리뷰 실호출 방지 (기록 fake 주입).
    reviewStore = _RecordingReviewStore();
    reviewGateway = _RecordingReviewGateway();
    StoreReviewService.instance =
        StoreReviewService(store: reviewStore, gateway: reviewGateway);
  });

  group('Seed model', () {
    test('dateKeyFor formats YYYY-MM-DD', () {
      expect(Seed.dateKeyFor(DateTime(2026, 9, 4)), '2026-09-04');
      expect(Seed.dateKeyFor(DateTime(2026, 1, 5)), '2026-01-05');
    });

    test('fertilizer typing ignores spaces and punctuation (#271)', () {
      expect(
        normalizeFertilizerText('"오늘도  잘 살아보세!"'),
        normalizeFertilizerText('오늘도잘살아보세'),
      );
      expect(
        normalizeFertilizerText('Life is good.'),
        normalizeFertilizerText('life is good'),
      );
      expect(
        normalizeFertilizerText('오늘도 잘 살아보세'),
        isNot(normalizeFertilizerText('내일도 잘 살아보세')),
      );
    });

    test('fromMap/toMap/copyWith round-trip', () {
      final seed = Seed(
        id: '2026-09-04',
        dateKey: '2026-09-04',
        quoteId: 'seed-1',
        status: SeedStatus.opened,
        createdAt: DateTime(2026, 9, 4),
        plantedAt: DateTime(2026, 9, 4),
        fertilizerStage: 2,
      );
      final restored = Seed.fromMap(
          seed.toMap()
            ..['createdAt'] = _FakeTimestamp(seed.createdAt)
            ..['plantedAt'] = _FakeTimestamp(seed.plantedAt));

      expect(restored.id, seed.id);
      expect(restored.dateKey, seed.dateKey);
      expect(restored.quoteId, seed.quoteId);
      expect(restored.status, seed.status);
      expect(restored.isOpened, isTrue);
      expect(restored.isLocked, isFalse);
      expect(restored.fertilizerStage, 2);
      expect(restored.hasFertilizedAt(2), isTrue);
    });

    test('fromMap migrates the legacy fertilizerUsed flag (#264)', () {
      final restored = Seed.fromMap({
        'id': '2026-09-04',
        'createdAt': _FakeTimestamp(DateTime(2026, 9, 4)),
        'growthStage': 3,
        'fertilizerUsed': true,
      });

      expect(restored.fertilizerStage, 3);
    });

    test('fromMap defaults a missing status to locked', () {
      final seed = Seed.fromMap({
        'id': 'x',
        'createdAt': _FakeTimestamp(DateTime(2026, 9, 4)),
      });

      expect(seed.status, SeedStatus.locked);
      expect(seed.isLocked, isTrue);
    });

    group('timeUntilNextStage (#138)', () {
      Seed growingAt(DateTime plantedAt) => Seed(
            id: '2026-09-04',
            dateKey: '2026-09-04',
            quoteId: 'seed-1',
            status: SeedStatus.growing,
            createdAt: plantedAt,
            plantedAt: plantedAt,
          );

      test('returns the remainder of the 2-hour stage', () {
        final seed = growingAt(DateTime(2026, 9, 4, 8));

        expect(seed.timeUntilNextStage(DateTime(2026, 9, 4, 9)),
            const Duration(hours: 1));
        expect(seed.timeUntilNextStage(DateTime(2026, 9, 4, 9, 37)),
            const Duration(minutes: 23));
      });

      test('resets to a full stage exactly on the boundary', () {
        final seed = growingAt(DateTime(2026, 9, 4, 8));

        expect(seed.timeUntilNextStage(DateTime(2026, 9, 4, 10)),
            const Duration(hours: 2));
      });

      test('returns zero when not growing or nearly complete', () {
        final plantedAt = DateTime(2026, 9, 4, 8);
        final locked = growingAt(plantedAt).copyWith(status: SeedStatus.locked);
        final complete =
            growingAt(plantedAt).copyWith(status: SeedStatus.complete);
        final growing = growingAt(plantedAt);

        expect(locked.timeUntilNextStage(DateTime(2026, 9, 4, 9)),
            Duration.zero);
        expect(complete.timeUntilNextStage(DateTime(2026, 9, 4, 9)),
            Duration.zero);
        // 5단계 도달(10시간 경과) = 완성 임박.
        expect(growing.timeUntilNextStage(DateTime(2026, 9, 4, 18)),
            Duration.zero);
      });
    });

    group('pendingGrowthStages (#244)', () {
      Seed growingAt(DateTime plantedAt) => Seed(
            id: '2026-09-04',
            dateKey: '2026-09-04',
            quoteId: 'seed-1',
            status: SeedStatus.growing,
            createdAt: plantedAt,
            plantedAt: plantedAt,
          );

      test('lists stages 1-4 after now', () {
        final seed = growingAt(DateTime(2026, 9, 4, 8));

        final pending = seed.pendingGrowthStages(DateTime(2026, 9, 4, 8, 30));

        expect(pending.map((e) => e.stage).toList(), [1, 2, 3, 4]);
        expect(pending.first.at, DateTime(2026, 9, 4, 10));
        expect(pending.last.at, DateTime(2026, 9, 4, 16));
      });

      test('skips past stages', () {
        final seed = growingAt(DateTime(2026, 9, 4, 8));

        final pending = seed.pendingGrowthStages(DateTime(2026, 9, 4, 13));

        expect(pending.map((e) => e.stage).toList(), [3, 4]);
      });

      test('returns empty when not growing', () {
        final plantedAt = DateTime(2026, 9, 4, 8);
        final locked = growingAt(plantedAt).copyWith(status: SeedStatus.locked);
        final complete =
            growingAt(plantedAt).copyWith(status: SeedStatus.complete);

        expect(locked.pendingGrowthStages(plantedAt), isEmpty);
        expect(complete.pendingGrowthStages(plantedAt), isEmpty);
        // 5단계 도달(10시간 경과) 이후에는 남은 단계가 없다.
        expect(
            growingAt(plantedAt)
                .pendingGrowthStages(DateTime(2026, 9, 4, 18)),
            isEmpty);
      });
    });

    group('formatGrowthTimer (#138)', () {
      test('formats HH:MM with two digits', () {
        expect(formatGrowthTimer(const Duration(minutes: 83)), '01:23');
        expect(formatGrowthTimer(const Duration(hours: 2)), '02:00');
        expect(formatGrowthTimer(const Duration(minutes: 23)), '00:23');
      });

      test('rounds sub-minute up and hides zero', () {
        expect(formatGrowthTimer(const Duration(seconds: 30)), '00:01');
        expect(formatGrowthTimer(Duration.zero), isEmpty);
        expect(formatGrowthTimer(const Duration(seconds: -5)), isEmpty);
      });
    });

    group('quoteFontSizeFor (#252)', () {
      test('short quotes keep the impact size', () {
        expect(quoteFontSizeFor('시작이 반이다.'), 26);
        expect(quoteFontSizeFor('가' * 40), 26);
      });

      test('mid quotes shrink one step', () {
        expect(quoteFontSizeFor('가' * 41), 22);
        expect(quoteFontSizeFor('가' * 60), 22);
      });

      test('long quotes shrink two steps', () {
        expect(quoteFontSizeFor('가' * 61), 18);
        expect(quoteFontSizeFor('가' * 82), 18);
      });
    });

    group('noon deadline (#147)', () {
      Seed lockedAt(DateTime createdAt) => Seed(
            id: '2026-09-04',
            dateKey: '2026-09-04',
            quoteId: '',
            status: SeedStatus.locked,
            createdAt: createdAt,
            plantedAt: createdAt,
          );

      test('locked seed is missed after 14:00 on the same day', () {
        final seed = lockedAt(DateTime(2026, 9, 4, 8));

        expect(seed.isMissed(DateTime(2026, 9, 4, 8)), isFalse);
        expect(seed.isMissed(DateTime(2026, 9, 4, 13, 59)), isFalse);
        // 마감 정각까지는 심을 수 있다.
        expect(seed.isMissed(DateTime(2026, 9, 4, 14)), isFalse);
        expect(seed.isMissed(DateTime(2026, 9, 4, 14, 0, 1)), isTrue);
        expect(seed.isMissed(DateTime(2026, 9, 4, 23)), isTrue);
      });

      test('missed applies to locked seeds of the same day only', () {
        final growing =
            lockedAt(DateTime(2026, 9, 4, 8)).copyWith(status: SeedStatus.growing);
        final yesterday = Seed(
          id: '2026-09-03',
          dateKey: '2026-09-03',
          quoteId: '',
          status: SeedStatus.locked,
          createdAt: DateTime(2026, 9, 3, 8),
          plantedAt: DateTime(2026, 9, 3, 8),
        );

        expect(growing.isMissed(DateTime(2026, 9, 4, 15)), isFalse);
        expect(yesterday.isMissed(DateTime(2026, 9, 4, 15)), isFalse);
      });

      test('reminderAt is 13:00 of the given day', () {
        expect(Seed.reminderAt(DateTime(2026, 9, 4, 8)),
            DateTime(2026, 9, 4, 13));
      });
    });
  });

  group('InMemorySeedRepository', () {
    test('getTodaySeed creates a locked seed for today', () async {
      final repo =
          InMemorySeedRepository(clock: () => DateTime(2026, 9, 4, 12));

      final seed = await repo.getTodaySeed();

      expect(seed.id, '2026-09-04');
      expect(seed.isLocked, isTrue);
      expect(seed.quoteId, isEmpty);
    });

    test('openSeed links the quote and marks opened', () async {
      final repo =
          InMemorySeedRepository(clock: () => DateTime(2026, 9, 4, 12));
      final seed = await repo.getTodaySeed();
      final quote = Quote(
        id: 'seed-1',
        text: 't',
        author: 'a',
        likes: 0,
        createdAt: DateTime(2026, 1, 1),
      );

      final opened =
          await repo.openSeed(seedId: seed.id, quote: quote);

      expect(opened.isOpened, isTrue);
      expect(opened.quoteId, 'seed-1');
    });

    test('openSeed twice throws', () async {
      final repo =
          InMemorySeedRepository(clock: () => DateTime(2026, 9, 4, 12));
      final seed = await repo.getTodaySeed();
      final quote = Quote(
        id: 'seed-1',
        text: 't',
        author: 'a',
        likes: 0,
        createdAt: DateTime(2026, 1, 1),
      );
      await repo.openSeed(seedId: seed.id, quote: quote);

      expect(
        () => repo.openSeed(seedId: seed.id, quote: quote),
        throwsStateError,
      );
    });

    test('unopened seed expires after midnight with no carryover', () async {
      var now = DateTime(2026, 9, 4, 23);
      final repo = InMemorySeedRepository(clock: () => now);
      await repo.getTodaySeed();

      now = DateTime(2026, 9, 5, 1);
      final next = await repo.getTodaySeed();
      final seeds = await repo.getSeedsStream().first;

      expect(next.id, '2026-09-05');
      expect(next.isLocked, isTrue);
      expect(
        seeds.firstWhere((s) => s.id == '2026-09-04').status,
        SeedStatus.expired,
      );
    });

    group('noon deadline (#147)', () {
      Quote testQuote() => Quote(
            id: 'seed-1',
            text: 't',
            author: 'a',
            likes: 0,
            createdAt: DateTime(2026, 1, 1),
          );

      test('today seed expires after 14:00 when unplanted', () async {
        final repo = InMemorySeedRepository(
            clock: () => DateTime(2026, 9, 4, 15));

        final seed = await repo.getTodaySeed();

        expect(seed.status, SeedStatus.expired);
      });

      test('planting after 14:00 throws', () async {
        var now = DateTime(2026, 9, 4, 8);
        final repo = InMemorySeedRepository(clock: () => now);
        final seed = await repo.getTodaySeed();

        now = DateTime(2026, 9, 4, 15);

        expect(
          () => repo.plantSeed(seedId: seed.id, quote: testQuote()),
          throwsStateError,
        );
      });

      test('planting at 14:00 sharp still works', () async {
        final repo = InMemorySeedRepository(
            clock: () => DateTime(2026, 9, 4, 14));
        final seed = await repo.getTodaySeed();

        final planted =
            await repo.plantSeed(seedId: seed.id, quote: testQuote());

        expect(planted.isGrowing, isTrue);
      });
    });

    test('applyFertilizer keeps the next stage at 2 hours under 1 hour (#272)',
        () async {
      var now = DateTime(2026, 9, 4, 8);
      final repo = InMemorySeedRepository(clock: () => now);
      final seed = await repo.getTodaySeed();
      await repo.plantSeed(
        seedId: seed.id,
        quote: Quote(
          id: 'seed-1',
          text: 't',
          author: 'a',
          likes: 0,
          createdAt: DateTime(2026, 1, 1),
        ),
      );

      // 1시간 30분 경과 → 다음 단계까지 30분 남은 상태.
      now = DateTime(2026, 9, 4, 9, 30);
      final fertilized = await repo.applyFertilizer(seedId: seed.id);

      // 현재 단계를 마무리하고 다음 단계의 경과 시간을 0으로 맞춘다.
      expect(fertilized.growthStage, 1);
      expect(fertilized.plantedAt,
          now.subtract(const Duration(hours: 2)));

      // 다음 단계는 2시간 온전히 유지된다.
      now = DateTime(2026, 9, 4, 11, 29);
      expect((await repo.getActiveSeed()).growthStage, 1);
      now = DateTime(2026, 9, 4, 11, 30);
      expect((await repo.getActiveSeed()).growthStage, 2);
    });

    test('applyFertilizer subtracts 1 hour when a stage is far ahead (#272)',
        () async {
      var now = DateTime(2026, 9, 4, 8);
      final repo = InMemorySeedRepository(clock: () => now);
      final seed = await repo.getTodaySeed();
      await repo.plantSeed(
        seedId: seed.id,
        quote: Quote(
          id: 'seed-1',
          text: 't',
          author: 'a',
          likes: 0,
          createdAt: DateTime(2026, 1, 1),
        ),
      );

      // 30분 경과 → 다음 단계까지 1시간 30분 남음.
      now = DateTime(2026, 9, 4, 8, 30);
      final fertilized = await repo.applyFertilizer(seedId: seed.id);

      expect(fertilized.growthStage, 0);
      expect(fertilized.plantedAt,
          now.subtract(const Duration(hours: 1, minutes: 30)));

      // 1시간 단축만 적용되어 다음 단계는 30분 뒤에 온다.
      now = DateTime(2026, 9, 4, 8, 59);
      expect((await repo.getActiveSeed()).growthStage, 0);
      now = DateTime(2026, 9, 4, 9, 0);
      expect((await repo.getActiveSeed()).growthStage, 1);
    });

    test('getActiveSeed yields to today when completion is stale (#109)',
        () async {
      var now = DateTime(2026, 9, 4, 12);
      final repo = InMemorySeedRepository(clock: () => now);
      final seed = await repo.getTodaySeed();
      final quote = Quote(
        id: 'seed-1',
        text: 't',
        author: 'a',
        likes: 0,
        createdAt: DateTime(2026, 1, 1),
      );
      await repo.plantSeed(seedId: seed.id, quote: quote);
      await repo.debugFastForward(
          seedId: seed.id, by: const Duration(hours: 10));

      // 당일 완성이면 그대로 표시한다.
      expect((await repo.getActiveSeed()).isComplete, isTrue);

      // 날짜가 바뀌면 지난 완성은 오늘 씨앗에 양보한다.
      now = DateTime(2026, 9, 5, 12);
      final active = await repo.getActiveSeed();
      expect(active.id, '2026-09-05');
      expect(active.isLocked, isTrue);
    });
  });

  group('SeedProvider', () {
    test('plant then complete harvests a fruit and reveals the quote',
        () async {
      final seedRepository = InMemorySeedRepository(
          clock: () => DateTime(2026, 9, 4, 12));
      final fruitRepository = InMemoryFruitRepository(
          clock: () => DateTime(2026, 9, 4, 12));
      final provider = SeedProvider(
        seedRepository: seedRepository,
        quoteRepository: InMemoryQuoteRepository(),
        fruitRepository: fruitRepository,
      );

      await provider.ensureTodaySeed();
      expect(provider.todaySeed, isNotNull);
      expect(provider.revealedQuote, isNull);

      await provider.plantSeed();
      expect(provider.todaySeed!.isGrowing, isTrue);
      // #46: 심자마자 명언이 바로 공개된다.
      expect(provider.revealedQuote, isNotNull);

      for (var i = 0; i < 5; i++) {
        await provider.debugAdvanceGrowth();
      }
      expect(provider.todaySeed!.isComplete, isTrue);
      expect(provider.revealedQuote, isNotNull);
      expect(provider.errorMessage, isNull);

      final fruits = await fruitRepository.getFruits();
      expect(fruits.length, 1);
      expect(fruits.first.text, provider.revealedQuote!.text);
    });

    test('plantSeedWithCustom plants the own quote (#129)', () async {
      final provider = _buildProvider();

      await provider.ensureTodaySeed();
      await provider.plantSeedWithCustom(
        text: '내가 쓴 한 줄',
        author: '나',
        theme: SeedTheme.peace,
      );

      expect(provider.todaySeed!.isGrowing, isTrue);
      expect(provider.revealedQuote!.text, '내가 쓴 한 줄');
      expect(provider.revealedQuote!.author, '나');
      expect(provider.revealedQuote!.theme, SeedTheme.peace);
      expect(provider.revealedQuote!.source, '직접 작성');
      expect(provider.errorMessage, isNull);
    });

    test('plantSeedWithCustom rejects bad input (#129)', () async {
      Future<String?> tryPlant(String text, String author, String theme) async {
        final provider = _buildProvider();
        await provider.ensureTodaySeed();
        await provider.plantSeedWithCustom(
          text: text,
          author: author,
          theme: theme,
        );
        return provider.errorMessage;
      }

      expect(await tryPlant('', '나', SeedTheme.peace), isNotNull);
      expect(await tryPlant('한 줄', '', SeedTheme.peace), isNotNull);
      expect(await tryPlant('한 줄', '나', 'nope'), isNotNull);
      expect(
          await tryPlant('가'.padRight(83, '나'), '나', SeedTheme.peace),
          isNotNull);

      // 실패해도 씨앗은 잠금 그대로다.
      final provider = _buildProvider();
      await provider.ensureTodaySeed();
      await provider.plantSeedWithCustom(
          text: '', author: '나', theme: SeedTheme.peace);
      expect(provider.todaySeed!.isLocked, isTrue);
      expect(provider.revealedQuote, isNull);
    });

    test('saveReview stores memo and score on the completed fruit',
        () async {
      final seedRepository = InMemorySeedRepository(
          clock: () => DateTime(2026, 9, 4, 12));
      final fruitRepository = InMemoryFruitRepository(
          clock: () => DateTime(2026, 9, 4, 12));
      final provider = SeedProvider(
        seedRepository: seedRepository,
        quoteRepository: InMemoryQuoteRepository(),
        fruitRepository: fruitRepository,
      );

      await provider.ensureTodaySeed();
      await provider.plantSeed();
      for (var i = 0; i < 5; i++) {
        await provider.debugAdvanceGrowth();
      }
      expect(provider.completedFruit, isNotNull);

      await provider.saveReview(memo: '잘 지켰다', fidelityScore: 5);

      expect(provider.completedFruit!.memo, '잘 지켰다');
      expect(provider.completedFruit!.fidelityScore, 5);
      expect(provider.errorMessage, isNull);
    });

    test('saveReview can edit the same day (#263)', () async {
      final provider = _buildProvider();

      await provider.ensureTodaySeed();
      await provider.plantSeed();
      await provider.debugCompleteNow();
      expect(provider.completedFruit, isNotNull);

      await provider.saveReview(memo: '첫 리뷰', fidelityScore: 4);
      expect(provider.completedFruit!.memo, '첫 리뷰');

      // 수확 당일에는 다시 저장해 수정할 수 있다.
      await provider.saveReview(memo: '바꾼 리뷰', fidelityScore: 1);
      expect(provider.completedFruit!.memo, '바꾼 리뷰');
      expect(provider.completedFruit!.fidelityScore, 1);
      expect(provider.errorMessage, isNull);
    });

    test('saveReview is read-only after the harvest day (#263)', () async {
      final provider = _buildProvider();

      await provider.ensureTodaySeed();
      await provider.plantSeed();
      await provider.debugCompleteNow();
      await provider.saveReview(memo: '당일 리뷰', fidelityScore: 3);

      // 날짜가 바뀌면 수정할 수 없다.
      DebugClock.shift(const Duration(days: 1));
      await provider.saveReview(memo: '다음날 리뷰', fidelityScore: 5);

      expect(provider.completedFruit!.memo, '당일 리뷰');
      expect(provider.completedFruit!.fidelityScore, 3);
    });

    test('applyFertilizer works once per stage and shortens by 1 hour (#264)',
        () async {
      var now = DateTime(2026, 9, 4, 8);
      final provider = _buildProvider(clock: () => now);

      await provider.ensureTodaySeed();
      await provider.plantSeed();
      expect(provider.todaySeed!.growthStage, 0);
      expect(provider.todaySeed!.fertilizerStage, Seed.fertilizerNone);

      final plantedAt = provider.todaySeed!.plantedAt;
      await provider.applyFertilizer();

      // 1시간만 당겨지므로 단계는 그대로 0이다.
      expect(provider.todaySeed!.growthStage, 0);
      expect(provider.todaySeed!.fertilizerStage, 0);
      expect(plantedAt.difference(provider.todaySeed!.plantedAt),
          Seed.fertilizerReduction);

      // 같은 단계에서는 두 번째 비료가 무시된다.
      await provider.applyFertilizer();
      expect(provider.todaySeed!.fertilizerStage, 0);
      expect(provider.todaySeed!.plantedAt, plantedAt.subtract(
          Seed.fertilizerReduction));

      // 1시간 뒤 다음 단계로 오르면 다시 비료를 줄 수 있다.
      now = now.add(const Duration(hours: 1));
      await provider.refreshGrowth();
      expect(provider.todaySeed!.growthStage, 1);

      await provider.applyFertilizer();
      expect(provider.todaySeed!.fertilizerStage, 1);
    });

    test('saveReview ignores an empty first save (#71)', () async {
      final provider = _buildProvider();

      await provider.ensureTodaySeed();
      await provider.plantSeed();
      await provider.debugCompleteNow();

      await provider.saveReview(memo: '', fidelityScore: 0);

      expect(provider.completedFruit!.isReviewed, isFalse);
      expect(provider.errorMessage, isNull);
    });

    test('debugAdvanceOneStage rises exactly one stage (#69)', () async {
      final provider = _buildProvider();

      await provider.ensureTodaySeed();
      await provider.plantSeed();
      expect(provider.todaySeed!.growthStage, 0);

      await provider.debugAdvanceOneStage();

      expect(provider.todaySeed!.isGrowing, isTrue);
      expect(provider.todaySeed!.growthStage, 1);
      expect(provider.errorMessage, isNull);
    });

    test('debugCompleteNow harvests immediately (#69)', () async {
      final provider = _buildProvider();

      await provider.ensureTodaySeed();
      await provider.plantSeed();
      expect(provider.todaySeed!.isGrowing, isTrue);

      await provider.debugCompleteNow();

      expect(provider.todaySeed!.isComplete, isTrue);
      expect(provider.revealedQuote, isNotNull);
      expect(provider.completedFruit, isNotNull);
      expect(provider.errorMessage, isNull);
    });

    test('a day passing expires locked seeds and creates a new one (#95)',
        () async {
      var now = DateTime(2026, 9, 4, 12);
      final provider = _buildProvider(clock: () => now);
      await provider.ensureTodaySeed();
      expect(provider.todaySeed!.id, '2026-09-04');

      // 하루가 지나면 만료되고 새 씨앗이 생긴다.
      now = now.add(const Duration(days: 1));
      await provider.refreshGrowth();

      expect(provider.todaySeed!.id, '2026-09-05');
      expect(provider.todaySeed!.isLocked, isTrue);
      expect(provider.errorMessage, isNull);
    });

    test('debugAdvanceDay moves the shared clock to a new seed (#115)',
        () async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();
      final before = provider.todaySeed!.id;

      await provider.debugAdvanceDay();

      expect(provider.todaySeed!.id, isNot(before));
      expect(provider.todaySeed!.isLocked, isTrue);
      expect(provider.errorMessage, isNull);
    });

    test('debugAdvanceHours grows the seed in small steps (#115)',
        () async {
      final provider =
          _buildProvider(themePicker: () => SeedTheme.vitality);
      await provider.ensureTodaySeed();
      await provider.plantSeed();
      final plantedId = provider.todaySeed!.id;

      await provider.debugAdvanceHours(1);
      expect(provider.todaySeed!.id, plantedId);
      expect(provider.todaySeed!.growthStage, 0);

      await provider.debugAdvanceHours(1);
      expect(provider.todaySeed!.id, plantedId);
      expect(provider.todaySeed!.growthStage, 1);
      expect(provider.errorMessage, isNull);
    });

    test('a day passing discards unreviewed stale completions (#113)',
        () async {
      var now = DateTime(2026, 9, 4, 12);
      final seedRepository = InMemorySeedRepository(
        clock: () => now,
        themePicker: () => SeedTheme.vitality,
      );
      final fruitRepository = InMemoryFruitRepository(clock: () => now);
      final provider = SeedProvider(
        seedRepository: seedRepository,
        quoteRepository: InMemoryQuoteRepository(),
        fruitRepository: fruitRepository,
      );
      await provider.ensureTodaySeed();
      await provider.plantSeed();

      now = now.add(const Duration(days: 1));
      await provider.refreshGrowth();

      // 일자 변경선: 지난 완성은 오늘 씨앗에 양보하고,
      // 미수확 이월분은 수확하지 않고 폐기한다.
      expect(provider.todaySeed!.id, '2026-09-05');
      expect(provider.todaySeed!.isLocked, isTrue);
      expect(await fruitRepository.getFruits(), isEmpty);
      expect(provider.errorMessage, isNull);
    });

    test('rollover prunes unreviewed fruits but keeps reviewed ones (#113)',
        () async {
      var now = DateTime(2026, 9, 4, 12);
      final seedRepository = InMemorySeedRepository(
        clock: () => now,
        themePicker: () => SeedTheme.vitality,
      );
      final fruitRepository = InMemoryFruitRepository(clock: () => now);
      final provider = SeedProvider(
        seedRepository: seedRepository,
        quoteRepository: InMemoryQuoteRepository(),
        fruitRepository: fruitRepository,
      );
      await provider.ensureTodaySeed();
      await provider.plantSeed();
      await provider.debugCompleteNow();
      expect(provider.todaySeed!.isComplete, isTrue);
      expect(provider.completedFruit, isNotNull);

      // 리뷰 없이 날짜가 바뀌면 미리뷰 열매는 폐기된다.
      now = now.add(const Duration(days: 1));
      await provider.refreshGrowth();

      expect(provider.todaySeed!.id, '2026-09-05');
      expect(provider.todaySeed!.isLocked, isTrue);
      expect(await fruitRepository.getFruits(), isEmpty);
      expect(provider.errorMessage, isNull);
    });

    test('reviewed fruits survive the rollover (#113)', () async {
      var now = DateTime(2026, 9, 4, 12);
      final seedRepository = InMemorySeedRepository(
        clock: () => now,
        themePicker: () => SeedTheme.vitality,
      );
      final fruitRepository = InMemoryFruitRepository(clock: () => now);
      final provider = SeedProvider(
        seedRepository: seedRepository,
        quoteRepository: InMemoryQuoteRepository(),
        fruitRepository: fruitRepository,
      );
      await provider.ensureTodaySeed();
      await provider.plantSeed();
      await provider.debugCompleteNow();
      await provider.saveReview(memo: '잘 지켰다', fidelityScore: 5);

      now = now.add(const Duration(days: 1));
      await provider.refreshGrowth();

      // 리뷰를 남긴 열매는 이월 후에도 보관에 남는다.
      expect(provider.todaySeed!.id, '2026-09-05');
      expect(provider.todaySeed!.isLocked, isTrue);
      final fruits = await fruitRepository.getFruits();
      expect(fruits.length, 1);
      expect(fruits.single.seedId, '2026-09-04');
      expect(fruits.single.isReviewed, isTrue);
      expect(provider.errorMessage, isNull);
    });

    group('completion notification callbacks (#140)', () {
      test('planting schedules completion 10 hours later', () async {
        final plantedAt = DateTime(2026, 9, 4, 8);
        DateTime? scheduledAt;
        final provider = _buildProvider(
          clock: () => plantedAt,
          onSeedPlanted: ({required completeAt}) async {
            scheduledAt = completeAt;
          },
        );
        await provider.ensureTodaySeed();
        await provider.plantSeed();

        expect(provider.todaySeed!.isGrowing, isTrue);
        expect(scheduledAt, plantedAt.add(const Duration(hours: 10)));
        expect(provider.errorMessage, isNull);
      });

      test('harvest cancels the scheduled completion', () async {
        var completedCalls = 0;
        final provider = _buildProvider(
          clock: () => DateTime(2026, 9, 4, 8),
          onSeedCompleted: () async {
            completedCalls++;
          },
        );
        await provider.ensureTodaySeed();
        await provider.plantSeed();
        await provider.debugCompleteNow();

        expect(provider.todaySeed!.isComplete, isTrue);
        expect(completedCalls, 1);
        expect(provider.errorMessage, isNull);
      });

      test('restart with a growing seed reschedules completion', () async {
        final clockTime = DateTime(2026, 9, 4, 8);
        final seedRepository = InMemorySeedRepository(
          clock: () => clockTime,
          themePicker: () => SeedTheme.vitality,
        );
        final fruitRepository = InMemoryFruitRepository(
          clock: () => clockTime,
        );
        final first = SeedProvider(
          seedRepository: seedRepository,
          quoteRepository: InMemoryQuoteRepository(),
          fruitRepository: fruitRepository,
        );
        await first.ensureTodaySeed();
        await first.plantSeed();

        DateTime? rescheduledAt;
        final restarted = SeedProvider(
          seedRepository: seedRepository,
          quoteRepository: InMemoryQuoteRepository(),
          fruitRepository: fruitRepository,
          onSeedPlanted: ({required completeAt}) async {
            rescheduledAt = completeAt;
          },
        );
        await restarted.ensureTodaySeed();

        expect(restarted.todaySeed!.isGrowing, isTrue);
        expect(rescheduledAt, clockTime.add(const Duration(hours: 10)));
        expect(restarted.errorMessage, isNull);
      });
    });

    group('deadline reminder callbacks (#147)', () {
      test('locked seed requests a reminder for 13:00', () async {
        DateTime? requestedAt;
        final provider = _buildProvider(
          clock: () => DateTime(2026, 9, 4, 8),
          onReminderDue: ({required reminderAt}) async {
            requestedAt = reminderAt;
          },
        );
        await provider.ensureTodaySeed();

        expect(provider.todaySeed!.isLocked, isTrue);
        expect(requestedAt, DateTime(2026, 9, 4, 13));
        expect(provider.errorMessage, isNull);
      });

      test('no reminder once growing or missed', () async {
        var calls = 0;
        final provider = _buildProvider(
          clock: () => DateTime(2026, 9, 4, 8),
          onReminderDue: ({required reminderAt}) async {
            calls++;
          },
        );
        await provider.ensureTodaySeed();
        await provider.plantSeed();
        expect(calls, 1);

        // 성장 중에는 다시 요청하지 않는다.
        await provider.ensureTodaySeed();
        expect(calls, 1);

        // 마감된 씨앗에도 요청하지 않는다.
        final missed = _buildProvider(
          clock: () => DateTime(2026, 9, 4, 15),
          onReminderDue: ({required reminderAt}) async {
            calls++;
          },
        );
        await missed.ensureTodaySeed();
        expect(missed.todaySeed!.status, SeedStatus.expired);
        expect(calls, 1);
      });
    });
  });

  group('SeedScreen', () {
    testWidgets('entering the tab refreshes growth state (#62)',
        (tester) async {
      // 사전 준비 없이 진입 → 화면이 직접 갱신해 씨앗을 준비한다.
      final provider = _buildProvider();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      expect(find.text('씨앗 심기'), findsOneWidget);
    });

    testWidgets('locked seed shows the plant button', (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      expect(find.text('씨앗 심기'), findsOneWidget);
      // #59: 말씨 탭 배경은 니어블랙 고정.
      // (하단 바는 셸이 상주로 들고 있어 화면 트리에 없음, #79.)
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, AppTheme.abyss);
    });

    testWidgets('missed seed shows the deadline notice (#147)',
        (tester) async {
      final provider =
          _buildProvider(clock: () => DateTime(2026, 9, 4, 15));
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      expect(provider.todaySeed!.status, SeedStatus.expired);
      expect(find.text('오늘의 씨앗이 마감되었어요'), findsOneWidget);
      // 마감 후에는 심기 버튼을 보여주지 않는다.
      expect(find.text('씨앗 심기'), findsNothing);
      expect(find.byType(ElevatedButton), findsNothing);
    });

    testWidgets('custom quote sheet plants the own quote (#129)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      expect(find.text('직접 쓰기'), findsOneWidget);

      await tester.tap(find.text('직접 쓰기'));
      await tester.pumpAndSettle();
      expect(find.text('직접 쓰기', skipOffstage: false), findsWidgets);

      // 본문·지은이를 적고 심으면 자작 명언이 바로 공개된다.
      await tester.enterText(
          find.byType(TextField).first, '내가 쓴 한 줄');
      await tester.enterText(find.byType(TextField).last, '나');
      await tester.pump();
      await tester.tap(find.text('이 명언으로 심기'));
      await tester.pumpAndSettle();

      expect(provider.todaySeed!.isGrowing, isTrue);
      expect(provider.revealedQuote!.text, '내가 쓴 한 줄');
      // #177: 표시 문구는 따옴표+단어 결합자가 들어가므로 같은 형태로 찾는다.
      expect(find.text('"${keepWordsTogether('내가 쓴 한 줄')}"'),
          findsOneWidget);
    });

    testWidgets('custom quote requires text and author (#129)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('직접 쓰기'));
      await tester.pumpAndSettle();

      // 비어 있으면 심기 버튼이 비활성화된다.
      final plantButton = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, '이 명언으로 심기'));
      expect(plantButton.onPressed, isNull);
      expect(provider.todaySeed!.isLocked, isTrue);
    });

    testWidgets('debug reset wipes seeds and restarts the morning',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();
      await provider.plantSeed();
      expect(provider.todaySeed!.isGrowing, isTrue);

      await provider.debugResetAllSeeds();

      // 심기 전 잠금 씨앗으로 돌아오고 시계는 오늘 아침 8시다.
      expect(provider.todaySeed!.isLocked, isTrue);
      expect(provider.revealedQuote, isNull);
      final now = DebugClock.now();
      expect(now.hour, 8);
      final seeds = provider.todaySeed!;
      expect(seeds.dateKey, Seed.dateKeyFor(now));
    });

    testWidgets('reset button restores the plant screen', (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();
      await provider.plantSeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('디버그: 씨앗 초기화'));
      await tester.pumpAndSettle();

      expect(provider.todaySeed!.isLocked, isTrue);
      expect(find.text('씨앗 심기'), findsOneWidget);
    });

    testWidgets('debug clock shows up and follows time buttons',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      // 공용 시계(고정 오전)와 같은 시각이 보인다.
      // (핀 고정 자체가 shift라 suffix가 붙을 수 있어 prefix로 본다.)
      expect(find.textContaining('⏰ 09-04 08:00'), findsOneWidget);

      await tester.tap(find.text('디버그: +1시간'));
      await tester.pumpAndSettle();

      // 버튼 효과(시각 이동 + 이동량)가 바로 보인다.
      expect(find.textContaining('⏰ 09-04 09:00'), findsOneWidget);
      final off = DebugClock.offset.inHours;
      expect(find.textContaining('($off h)'), findsOneWidget);
    });

    testWidgets('expired seed still responds to time buttons',
        (tester) async {
      // 저장소 시계는 15시에 고정하고 공용 시계만 움직인다.
      // 씨앗 상태는 그대로여도 시각 표시는 바뀌어야 한다.
      final provider =
          _buildProvider(clock: () => DateTime(2026, 9, 4, 15));
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      expect(find.textContaining('⏰ 09-04 08:00'), findsOneWidget);

      await tester.tap(find.text('디버그: +1시간'));
      await tester.pumpAndSettle();

      expect(provider.todaySeed!.status, SeedStatus.expired);
      expect(find.textContaining('⏰ 09-04 09:00'), findsOneWidget);
    });

    testWidgets('locked seed centers the date below the title (#163)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      // 날짜가 이미지 아래·버튼 위 중앙 클러스터에 있다.
      final dateDy = tester.getCenter(find.text('2026-09-04')).dy;
      final imageDy = tester.getCenter(find.byType(Image)).dy;
      final buttonDy = tester.getCenter(find.text('씨앗 심기')).dy;
      expect(dateDy, greaterThan(imageDy));
      expect(dateDy, lessThan(buttonDy));
    });

    testWidgets('locked seed shows the 2PM cutoff notice (#161)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      expect(find.text('씨앗은 2시까지만 받을 수 있어요!'), findsOneWidget);
      expect(find.text('씨앗 심기'), findsOneWidget);
    });

    testWidgets('dot images use nearest-neighbor filtering (#160)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      // 심기 전 씨앗 이미지.
      expect(
        tester.widget<Image>(find.byType(Image)).filterQuality,
        FilterQuality.none,
      );
      // #160: 75px 소스의 정수배(1x)로 표시한다.
      expect(tester.widget<Image>(find.byType(Image)).width, 75);

      // 성장 중 에셋 이미지.
      await provider.plantSeed();
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsWidgets);
      for (final image in tester.widgetList<Image>(find.byType(Image))) {
        expect(image.filterQuality, FilterQuality.none);
      }
      // #160: 170px 소스의 정수배로 표시한다.
      // #217 후속: 성장 에셋 170 → 150으로 축소 (해상도 유지).
      expect(
        find.byWidgetPredicate((w) =>
            w is ConstrainedBox && w.constraints.maxWidth == 150),
        findsOneWidget,
      );
    });

    testWidgets('growing quote hides the explanation behind a button (#216)',
        (tester) async {
      final provider = SeedProvider(
        seedRepository: InMemorySeedRepository(
            themePicker: () => SeedTheme.growth),
        quoteRepository: InMemoryQuoteRepository(seed: [
          Quote(
            id: 'q-expl',
            text: '천 리 길도 한 걸음부터.',
            author: '노자',
            likes: 0,
            createdAt: DateTime(2026, 9, 4),
            theme: SeedTheme.growth,
            source: '국립국어원 우리말샘',
            explanation: '일단 시작하라는 말이에요.',
          ),
        ]),
        fruitRepository: InMemoryFruitRepository(),
      );
      await provider.ensureTodaySeed();
      await provider.plantSeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      // 해설은 버튼 뒤에 숨어 있다.
      expect(find.text('해설 보기'), findsOneWidget);
      expect(find.text(keepWordsTogether('일단 시작하라는 말이에요.')),
          findsNothing);

      // 버튼을 누르면 해설이 보인다 (#177 줄바꿈 방지 포함).
      await tester.tap(find.text('해설 보기'));
      await tester.pumpAndSettle();
      expect(find.text(keepWordsTogether('일단 시작하라는 말이에요.')),
          findsOneWidget);
      expect(find.text('해설 닫기'), findsOneWidget);
    });

    testWidgets('growth timer sits centered above the asset (#163)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();
      await provider.plantSeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      // 타이머가 에셋보다 위에, 화면 중앙대에 있다.
      final labelDy = tester.getCenter(find.text('다음 성장까지')).dy;
      final imageDy = tester.getCenter(find.byType(Image)).dy;
      expect(labelDy, lessThan(imageDy));
      final height = tester.view.physicalSize.height /
          tester.view.devicePixelRatio;
      expect(labelDy,
          inInclusiveRange(height * 0.25, height * 0.75));
    });

    testWidgets('missed seed hides the 2PM cutoff notice (#161)',
        (tester) async {
      final provider =
          _buildProvider(clock: () => DateTime(2026, 9, 4, 15));
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      expect(find.text('오늘의 씨앗이 마감되었어요'), findsOneWidget);
      expect(find.text('씨앗은 2시까지만 받을 수 있어요!'), findsNothing);
    });

    testWidgets('completed seed advances to the next day (#109)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();
      await provider.plantSeed();
      await provider.debugCompleteNow();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      // 완성 화면에도 디버그 날짜 이동이 있다.
      expect(find.text('디버그: +1일'), findsOneWidget);

      // 완성 상태에서 +1일을 누르면 다음 날 새 씨앗(심기 전)이 보인다.
      await tester.tap(find.text('디버그: +1일'));
      await tester.pumpAndSettle();

      expect(find.text('씨앗 심기'), findsOneWidget);
    });

    testWidgets('tab switch blends the bar color without sliding (#77)',
        (tester) async {
      Color barColor() {
        final box = tester.widget<DecoratedBox>(
          find.descendant(
            of: find.byType(AnimatedContainer),
            matching: find.byType(DecoratedBox),
          ),
        );
        return (box.decoration as BoxDecoration).color!;
      }

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            bottomNavigationBar: MainBottomNav(currentIndex: 0),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(barColor(), AppTheme.abyss);

      // 탭 전환 → 애니메이션 중간에는 양쪽 끝색과 다른 보간색이다.
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            bottomNavigationBar: MainBottomNav(currentIndex: 1),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 125));

      final mid = barColor();
      expect(mid, isNot(AppTheme.abyss));
      expect(mid, isNot(AppTheme.navGardenLight));

      await tester.pumpAndSettle();
      expect(barColor(), AppTheme.navGardenLight);
    });

    testWidgets('tab bar top padding is painted with the tab color (#81)',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            bottomNavigationBar: MainBottomNav(currentIndex: 0),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 상단 패딩이 색상 컨테이너 안에 있어야 배경 노출 줄이 생기지 않는다.
      expect(
        find.descendant(
          of: find.byType(AnimatedContainer),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Padding &&
                w.padding == const EdgeInsets.only(top: 8),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('plant reveals the quote at once with growth below',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();

      expect(find.text('씨앗 심기'), findsNothing);
      // #46: 심자마자 명언이 보이고, 그 아래 성장 에셋이 그려진다.
      expect(provider.revealedQuote, isNotNull);
      expect(find.textContaining(keepWordsTogether(provider.revealedQuote!.text)),
          findsOneWidget);
      // #57: 성장 형태(에셋)만 보이고 단계·안내 문구는 없다.
      expect(find.textContaining('단계 성장 중'), findsNothing);
      expect(find.textContaining('2시간마다'), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      // #163에서 명언·에셋 1:1 + 가운데 타이머로 변경 (종전 6:4).
      final growingFlexes = tester
          .widgetList<Expanded>(find.byType(Expanded))
          .map((e) => e.flex)
          .toList();
      expect(growingFlexes[0], 1);
      expect(growingFlexes[1], 1);

      // #64: 디버그 5초 간격이라 +1단계는 1단계만 오른다.
      await tester.tap(find.text('디버그: +1단계'));
      await tester.pumpAndSettle();

      expect(provider.todaySeed!.isGrowing, isTrue);
      expect(provider.todaySeed!.growthStage, 1);

      // #69: 열매 만들기는 남은 단계 전부 진행해 즉시 완성한다.
      await tester.tap(find.text('디버그: 열매 만들기'));
      await tester.pumpAndSettle();

      expect(provider.todaySeed!.isComplete, isTrue);
      expect(find.textContaining(keepWordsTogether(provider.revealedQuote!.text)),
          findsOneWidget);
    });

    testWidgets('fertilizer sheet re-reads the quote before applying (#264)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();

      final quote = provider.revealedQuote!;
      final plantedAt = provider.todaySeed!.plantedAt;

      // 비료 버튼을 누르면 명언을 다시 보여 주는 확인 시트가 열린다.
      await tester.tap(find.byKey(const ValueKey('fertilizer-button')));
      await tester.pumpAndSettle();

      expect(find.text('비료를 주기 전에 오늘의 말씨를 한 번 더 읽어보세요.'),
          findsOneWidget);
      final prompt = FertilizerPrompt(quote.text);
      expect(find.textContaining(keepWordsTogether(prompt.masked)), findsOneWidget);
      await tester.tap(find.text('원문 보기'));
      await tester.pumpAndSettle();
      expect(find.textContaining(keepWordsTogether(quote.text)), findsNWidgets(2));
      await tester.tap(find.text('빈칸 다시 보기'));
      await tester.pumpAndSettle();
      expect(find.text('— ${quote.author}'), findsWidgets);

      // 인증 전에는 비료를 줄 수 없다.
      var confirm = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('fertilizer-confirm')));
      expect(confirm.onPressed, isNull);

      // 공백을 달리 적어도 빈칸 입력으로 인증된다.
      await tester.enterText(
        find.byKey(const ValueKey('fertilizer-typing-field')),
        '  ${prompt.answers.join('   ')}  ',
      );
      await tester.pumpAndSettle();
      confirm = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('fertilizer-confirm')));
      expect(confirm.onPressed, isNotNull);

      // 확인을 누르면 이번 단계 성장이 1시간 당겨진다.
      await tester.tap(find.byKey(const ValueKey('fertilizer-confirm')));
      await tester.pumpAndSettle();

      expect(provider.todaySeed!.fertilizerStage, 0);
      expect(plantedAt.difference(provider.todaySeed!.plantedAt),
          Seed.fertilizerReduction);
      expect(find.text('이번 단계 비료를 주었어요 · 1시간 단축'), findsOneWidget);
      expect(find.byKey(const ValueKey('fertilizer-button')), findsNothing);
    });

    testWidgets('fertilizer typing must match the quote (#271)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('fertilizer-button')));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.byKey(const ValueKey('fertilizer-typing-field')), '빈칸에 맞지 않는 다른 문장입니다');
      await tester.pumpAndSettle();

      expect(find.text('빈칸에 들어갈 말을 다시 확인해 주세요.'), findsOneWidget);
      final confirm = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('fertilizer-confirm')));
      expect(confirm.onPressed, isNull);
    });

    testWidgets('fertilizer voice tab requires a recording (#271)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('fertilizer-button')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('음성 녹음'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('fertilizer-record-button')),
          findsOneWidget);
      final confirm = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('fertilizer-confirm')));
      expect(confirm.onPressed, isNull);
    });

    testWidgets('long quotes render smaller, short quotes keep 26 (#252)',
        (tester) async {
      SeedProvider buildWithQuote(Quote quote) {
        return SeedProvider(
          seedRepository: InMemorySeedRepository(
              themePicker: () => SeedTheme.peace),
          quoteRepository: InMemoryQuoteRepository(seed: [quote]),
          fruitRepository: InMemoryFruitRepository(),
        );
      }

      TextStyle quoteStyleOf(Quote quote) {
        final finder =
            find.textContaining(keepWordsTogether(quote.text));
        expect(finder, findsOneWidget);
        return tester.widget<Text>(finder).style!;
      }

      final longQuote = Quote(
        id: 'long-1',
        text: '가' * 82,
        author: '작자',
        likes: 0,
        createdAt: DateTime(2026, 9, 4),
        theme: SeedTheme.peace,
      );
      final longProvider = buildWithQuote(longQuote);
      await longProvider.ensureTodaySeed();
      await tester.pumpWidget(_wrap(longProvider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();
      expect(quoteStyleOf(longQuote).fontSize, 18);

      final shortQuote = Quote(
        id: 'short-1',
        text: '시작이 반이다.',
        author: '작자',
        likes: 0,
        createdAt: DateTime(2026, 9, 4),
        theme: SeedTheme.peace,
      );
      final shortProvider = buildWithQuote(shortQuote);
      await shortProvider.ensureTodaySeed();
      await tester.pumpWidget(_wrap(shortProvider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();
      expect(quoteStyleOf(shortQuote).fontSize, 26);
    });

    testWidgets('growing seed shows the timer below, completion hides it (#138)',
        (tester) async {
      // 심은 지 61분째: 라벨 + 타이머가 씨앗 아래에 보인다.
      // (공용 시계 고정 08:00 기준.)
      final plantedBase = DateTime(2026, 9, 4, 7);
      final provider = _buildProvider(clock: () => plantedBase);
      await provider.ensureTodaySeed();
      await provider.plantSeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      expect(provider.todaySeed!.isGrowing, isTrue);
      expect(find.text('다음 성장까지'), findsOneWidget);
      expect(
          find.textContaining(RegExp(r'^\d\d:\d\d$')), findsOneWidget);

      // 완성되면 타이머 대신 완성 화면이 보인다.
      await tester.tap(find.text('디버그: 열매 만들기'));
      await tester.pumpAndSettle();

      expect(provider.todaySeed!.isComplete, isTrue);
      expect(find.text('다음 성장까지'), findsNothing);
      expect(find.textContaining(RegExp(r'^\d\d:\d\d$')), findsNothing);
      expect(find.text('열매가 완성되었어요'), findsNothing);
    });

    testWidgets('final stage shows only the completion phrase (#138)',
        (tester) async {
      // 저장소 시각은 심은 직후로 고정하고, 공용 시계만 완성 단계로 미룬다.
      // (공용 시계 고정 08:00에서 +10시간.)
      final plantedBase = DateTime(2026, 9, 4, 8);
      final provider = _buildProvider(clock: () => plantedBase);
      await provider.ensureTodaySeed();
      await provider.plantSeed();
      DebugClock.shift(const Duration(hours: 10));

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      // 아직 수확 전(성장 중)이지만 남은시간은 0 → 문구만 남는다.
      expect(provider.todaySeed!.isGrowing, isTrue);
      expect(find.text('열매가 완성되었어요'), findsOneWidget);
      expect(find.text('다음 성장까지'), findsNothing);
      expect(find.textContaining(RegExp(r'^\d\d:\d\d$')), findsNothing);
    });

    testWidgets('locked screen advances the day (#95)', (tester) async {
      // 공용 시계 기반: 버튼이 앱 날짜를 직접 미룬다 (#115).
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      final before = provider.todaySeed!.id;
      expect(find.text(before), findsOneWidget);

      await tester.tap(find.text('디버그: +1일'));
      await tester.pumpAndSettle();

      expect(provider.todaySeed!.id, isNot(before));
      expect(provider.todaySeed!.isLocked, isTrue);
      expect(find.text('씨앗 심기'), findsOneWidget);
    });

    testWidgets('advancing the day rolls over to a new seed (#109)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();
      final plantedId = provider.todaySeed!.id;

      await tester.tap(find.text('디버그: +1일'));
      await tester.pumpAndSettle();

      // 일자 변경선: 지난 완성은 오늘 씨앗에 양보해 새 잠금 씨앗이 보인다.
      expect(provider.todaySeed!.id, isNot(plantedId));
      expect(provider.todaySeed!.isLocked, isTrue);
      expect(find.text('씨앗 심기'), findsOneWidget);
    });

    testWidgets('advancing hours grows the seed step by step (#115)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();
      expect(provider.todaySeed!.growthStage, 0);

      await tester.tap(find.text('디버그: +1시간'));
      await tester.pumpAndSettle();
      expect(provider.todaySeed!.growthStage, 0);

      await tester.tap(find.text('디버그: +1시간'));
      await tester.pumpAndSettle();
      expect(provider.todaySeed!.growthStage, 1);
    });

    testWidgets('growing quote shows its source on demand (#123)',
        (tester) async {
      final quote = Quote(
        id: 'q-source',
        text: '시간을 아껴라',
        author: '작자',
        likes: 0,
        createdAt: DateTime(2026, 1, 1),
        theme: SeedTheme.growth,
        source: '한국어 위키인용집 (CC BY-SA 4.0)',
      );
      final provider = SeedProvider(
        seedRepository: InMemorySeedRepository(
            themePicker: () => SeedTheme.growth),
        quoteRepository: InMemoryQuoteRepository(seed: [quote]),
        fruitRepository: InMemoryFruitRepository(),
      );
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();

      // 출처가 있는 명언에만 출처 버튼이 있다.
      await tester.tap(find.text('출처'));
      await tester.pumpAndSettle();

      expect(find.text('명언 출처'), findsOneWidget);
      expect(find.text('한국어 위키인용집 (CC BY-SA 4.0)'),
          findsOneWidget);
    });

    testWidgets('quote without source hides the source button (#123)',
        (tester) async {
      final provider = _buildProvider();
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();

      // 기본 7시드에는 출처가 없어 버튼이 없다.
      expect(find.text('출처'), findsNothing);
    });

    testWidgets('locked seed shows the themed seed image', (tester) async {
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      expect(find.text('성장 씨앗이 도착했어요'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('completed quote is minimal: no tags, header, or guide',
        (tester) async {
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();
      // #69: 열매 만들기로 즉시 완성한다.
      await tester.tap(find.text('디버그: 열매 만들기'));
      await tester.pumpAndSettle();

      // 완성 화면에는 태그·안내 문구를 노출하지 않는다.
      // #191: 테마 라벨('○○ 열매') 1개만 허용한다.
      expect(find.textContaining('#'), findsNothing);
      expect(find.textContaining('열매'), findsOneWidget);
      expect(find.text('성장 열매'), findsOneWidget);
      expect(find.textContaining('보관 탭에서'), findsNothing);
      expect(find.text('— 노자'), findsOneWidget);
      // #51: 완성 시 명언과 함께 열매 이미지가 나온다 (명언 2/3 : 열매 1/3).
      expect(find.byType(Image), findsOneWidget);
      // #217: 완성 열매는 큰 사이즈(2x = 300) 유지.
      expect(
        find.byWidgetPredicate((w) =>
            w is ConstrainedBox && w.constraints.maxWidth == 300),
        findsOneWidget,
      );
      final completedFlexes = tester
          .widgetList<Expanded>(find.byType(Expanded))
          .map((e) => e.flex)
          .toList();
      expect(completedFlexes[0], 2);
      expect(completedFlexes[1], 1);
    });

    testWidgets('tapping the completed quote opens the review sheet',
        (tester) async {
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();
      // #69: 열매 만들기로 즉시 완성한다.
      await tester.tap(find.text('디버그: 열매 만들기'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('— 노자'));
      await tester.pumpAndSettle();

      expect(find.text('오늘의 점수'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '오늘 잘 지켰다');
      await tester.tap(find.byKey(const ValueKey('score-5')));
      await tester.pump();
      await tester.tap(find.text('리뷰 저장하기'));
      await tester.pumpAndSettle();

      expect(provider.completedFruit!.memo, '오늘 잘 지켰다');
      expect(provider.completedFruit!.fidelityScore, 5);
      expect(find.text('리뷰 저장하기'), findsNothing);
      // #153: 별점 5 저장 직후 스토어 리뷰를 1회 요청한다.
      expect(reviewGateway.requests, 1);

      // #263: 수확 당일에는 저장 후에도 수정할 수 있다.
      expect(find.text('눌러서 오늘의 리뷰 수정하기'), findsOneWidget);
      await tester.tap(find.text('— 노자'));
      await tester.pumpAndSettle();

      expect(find.text('오늘 잘 지켰다'), findsOneWidget);
      expect(find.text('리뷰 저장하기'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);

      // 저장된 리뷰를 고쳐 다시 저장할 수 있다.
      await tester.enterText(find.byType(TextField), '조금 고친 리뷰');
      await tester.tap(find.byKey(const ValueKey('score-3')));
      await tester.pump();
      await tester.tap(find.text('리뷰 저장하기'));
      await tester.pumpAndSettle();

      expect(provider.completedFruit!.memo, '조금 고친 리뷰');
      expect(provider.completedFruit!.fidelityScore, 3);
    });

    testWidgets('fresh harvest celebrates with rain and pop (#210)',
        (tester) async {
      GrowthStageImage.debugStill = false;
      addTearDown(() => GrowthStageImage.debugStill = true);
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pump();
      await provider.debugCompleteNow();
      await tester.pump();

      // 열매 비가 내리면서 열매가 튀어오른다.
      expect(find.byType(FruitRain), findsOneWidget);
      Finder pop() => find.byKey(const ValueKey('harvest-pop'));
      expect(pop(), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      final mid = tester.widget<Transform>(pop()).transform;
      expect(mid.entry(0, 0), isNot(1.0));

      // 3초 버스트가 끝나면 비가 그치고 열매가 자리잡는다.
      await tester.pump(const Duration(seconds: 4));
      expect(find.byType(FruitRain), findsNothing);
      await tester.pumpAndSettle();
      final done = tester.widget<Transform>(pop()).transform;
      expect(done.entry(0, 0), 1.0);
    });

    testWidgets('reviewed harvest shows quietly (#210)', (tester) async {
      GrowthStageImage.debugStill = false;
      addTearDown(() => GrowthStageImage.debugStill = true);
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pump();
      await provider.debugCompleteNow();
      await tester.pump();

      // 미리뷰에는 축하한다.
      expect(find.byType(FruitRain), findsOneWidget);

      // 리뷰 저장 후 재진입: 조용히 보인다.
      await provider.saveReview(memo: '잘 살았다', fidelityScore: 5);
      await tester.pumpWidget(_wrap(provider));
      await tester.pump();

      expect(find.byType(FruitRain), findsNothing);
      Finder pop() => find.byKey(const ValueKey('harvest-pop'));
      expect(pop(), findsOneWidget);
      expect(tester.widget<Transform>(pop()).transform.entry(0, 0), 1.0);
    });

    testWidgets('growing seed shows its planted type (#191)',
        (tester) async {
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();

      expect(find.text('성장 씨앗이 자라는 중이에요'), findsOneWidget);
    });

    testWidgets('completed fruit shows its seed type (#191)',
        (tester) async {
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();
      await provider.plantSeed();
      await provider.debugCompleteNow();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      expect(find.text('성장 열매'), findsOneWidget);
      // #153: 미리뷰에는 유도 배너가 보인다 (기존 안내는 배너로 대체).
      expect(find.byKey(const ValueKey('review-nudge')), findsOneWidget);
      expect(find.text(keepWordsTogether('리뷰를 남기면 정원에 심어져요')),
          findsOneWidget);
    });

    testWidgets('review nudge opens the review sheet (#153)',
        (tester) async {
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();
      await provider.plantSeed();
      await provider.debugCompleteNow();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      // 배너 탭 → 리뷰 시트가 열린다 (바깥 탭 핸들러 경유).
      await tester.tap(find.byKey(const ValueKey('review-nudge')));
      await tester.pumpAndSettle();
      expect(find.text('오늘의 점수'), findsOneWidget);
    });

    testWidgets('review nudge hides after review (#153)', (tester) async {
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();
      await provider.plantSeed();
      await provider.debugCompleteNow();
      await provider.saveReview(memo: '잘 살았다', fidelityScore: 5);

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      // 리뷰 완료 후에는 배너 대신 수정/보기 안내만 보인다.
      expect(find.byKey(const ValueKey('review-nudge')), findsNothing);
      // #263: 수확 당일에는 수정 안내가 나온다.
      expect(find.text('눌러서 오늘의 리뷰 수정하기'), findsOneWidget);
    });
  });

  group('growth stage animation (#154)', () {
    test('pulse period is relaxed (#217 후속)', () {
      // 두근거림이 빠르다는 피드백이라 1200 → 1500ms로 연장.
      expect(GrowthStageImage.swayPeriod,
          const Duration(milliseconds: 1500));
    });

    List<String> shownPaths(WidgetTester tester) => tester
        .widgetList<Image>(find.byType(Image))
        .map((w) => (w.image as AssetImage).assetName)
        .toList();

    Finder swayOf() => find.descendant(
          of: find.byType(GrowthStageImage),
          matching: find.byWidgetPredicate((w) => w is Transform),
        );

    testWidgets('stage advance crossfades old into new', (tester) async {
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();
      expect(shownPaths(tester), ['assets/images/lemon_seed.png']);

      // +1단계: 전환 중에는 이전·현재 에셋이 함께 보인다.
      await tester.tap(find.text('디버그: +1단계'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        shownPaths(tester),
        containsAll(
            ['assets/images/lemon_seed.png', 'assets/images/lemon-1.png']),
      );

      // 전환이 끝나면 현재 단계만 남는다.
      await tester.pumpAndSettle();
      expect(shownPaths(tester), ['assets/images/lemon-1.png']);
    });

    testWidgets('entry reveals a change since last seen', (tester) async {
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();
      expect(shownPaths(tester), ['assets/images/lemon_seed.png']);

      // 화면 밖에서 단계가 올라도, 다시 들어오면 변화를 보여준다.
      await provider.debugAdvanceOneStage();
      await tester.pumpWidget(_wrap(provider));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        shownPaths(tester),
        containsAll(
            ['assets/images/lemon_seed.png', 'assets/images/lemon-1.png']),
      );

      await tester.pumpAndSettle();
      expect(shownPaths(tester), ['assets/images/lemon-1.png']);
    });

    testWidgets('day change does not flash yesterday image (#207)',
        (tester) async {
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('디버그: +1단계'));
      await tester.pumpAndSettle();
      expect(shownPaths(tester), ['assets/images/lemon-1.png']);

      // 다음날: 어제 완성 → 오늘 새 씨앗. 심자마자 첫 프레임부터
      // 오늘 씨앗만 보이고 전날(lemon-1) 플래시가 없다.
      await provider.debugCompleteNow();
      await provider.debugAdvanceDay();
      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      expect(find.text('씨앗 심기'), findsOneWidget);
      await tester.tap(find.text('씨앗 심기'));
      await tester.pump();
      expect(shownPaths(tester), ['assets/images/lemon_seed.png']);
    });

    testWidgets('sways around the ground pivot while growing',
        (tester) async {
      GrowthStageImage.debugStill = false;
      addTearDown(() => GrowthStageImage.debugStill = true);
      final provider =
          _buildProvider(themePicker: () => SeedTheme.growth);
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();
      await tester.tap(find.text('씨앗 심기'));
      // 흔들림은 무한 반복이라 settle 대신 고정 펌프로만 진행한다.
      await tester.pump(const Duration(milliseconds: 100));

      // 맥박 확대/축소로 두근거린다: 단일 Transform, 전단 없음 (#208).
      expect(swayOf(), findsOneWidget);
      expect(tester.widget<Transform>(swayOf()).filterQuality,
          FilterQuality.none);

      // 한 주기(1.2초)를 샘플링하면 커졌다 작아졌다 한다.
      final scales = <double>[];
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        final m = tester.widget<Transform>(swayOf()).transform;
        expect(m.entry(0, 1), 0);
        scales.add(m.entry(0, 0));
      }
      expect(scales.reduce((a, b) => a > b ? a : b), greaterThan(1.0));
      expect(scales.toSet().length, greaterThan(1));
    });
  });

  group('delivery gate (#196)', () {
    Seed lockedSeed() => Seed(
          id: '2026-09-04',
          dateKey: '2026-09-04',
          quoteId: '',
          status: SeedStatus.locked,
          createdAt: DateTime(2026, 9, 4),
          plantedAt: DateTime(2026, 9, 4),
        );

    test('isAwaitingDelivery before the delivery time', () {
      expect(
        lockedSeed().isAwaitingDelivery(
          DateTime(2026, 9, 4, 7, 59),
          DateTime(2026, 9, 4, 8),
        ),
        isTrue,
      );
      expect(
        lockedSeed().isAwaitingDelivery(
          DateTime(2026, 9, 4, 8),
          DateTime(2026, 9, 4, 8),
        ),
        isFalse,
      );
    });

    test('isAwaitingDelivery ignores non-locked and past seeds', () {
      final growing = lockedSeed().copyWith(status: SeedStatus.growing);
      expect(
        growing.isAwaitingDelivery(
          DateTime(2026, 9, 4, 7),
          DateTime(2026, 9, 4, 8),
        ),
        isFalse,
      );
      expect(
        lockedSeed().isAwaitingDelivery(
          DateTime(2026, 9, 5, 7),
          DateTime(2026, 9, 5, 8),
        ),
        isFalse,
      );
    });

    test('provider opens seed after seedTime even within 12h of harvest', () async {
      DebugClock.reset();
      DebugClock.shift(
          DateTime(2026, 9, 3, 13).difference(DateTime.now()));
      final provider = _buildProvider(
        clock: DebugClock.now,
        themePicker: () => SeedTheme.growth,
        seedTimeLoader: () async => '08:00',
      );
      // 9/3 13:00 심기 → 10시간 경과(23:00) 후 수확 + 리뷰까지 마친다.
      await provider.ensureTodaySeed();
      await provider.plantSeed();
      DebugClock.shift(const Duration(hours: 10));
      await provider.refreshGrowth();
      await provider.ensureTodaySeed();
      await provider.saveReview(memo: '잘 살았다', fidelityScore: 5);

      // 다음날 배달 시각(08:00)이 되면 수확 9.5시간이라도 무조건 열린다.
      // (수확 12시간 쿨다운 폐지 — 배달 시각이 이긴다.)
      DebugClock.shift(const Duration(hours: 9, minutes: 30));
      await provider.ensureTodaySeed();
      expect(provider.todaySeed!.isLocked, isTrue);
      expect(provider.deliveryPending, isFalse);
      expect(provider.deliveryGateReason, isEmpty);

      // 바로 심을 수 있다.
      await provider.plantSeed();
      expect(provider.todaySeed!.isGrowing, isTrue);
    });

    test('provider pends locked seed before seedTime', () async {
      DebugClock.reset();
      DebugClock.shift(
          DateTime(2026, 9, 4, 7).difference(DateTime.now()));
      final provider = _buildProvider(
        clock: DebugClock.now,
        themePicker: () => SeedTheme.growth,
        seedTimeLoader: () async => '08:00',
      );
      await provider.ensureTodaySeed();

      expect(provider.todaySeed!.isLocked, isTrue);
      expect(provider.deliveryPending, isTrue);
      expect(provider.deliveryGateReason, 'delivery');

      // 대기 중 심기는 막힌다.
      await provider.plantSeed();
      expect(provider.todaySeed!.isLocked, isTrue);
      expect(provider.errorMessage, contains('deliverable'));
    });

    test('provider releases locked seed after seedTime', () async {
      DebugClock.reset();
      DebugClock.shift(
          DateTime(2026, 9, 4, 9).difference(DateTime.now()));
      final provider = _buildProvider(
        clock: DebugClock.now,
        themePicker: () => SeedTheme.growth,
        seedTimeLoader: () async => '08:00',
      );
      await provider.ensureTodaySeed();

      expect(provider.deliveryPending, isFalse);
      await provider.plantSeed();
      expect(provider.todaySeed!.isGrowing, isTrue);
    });

    testWidgets('shows coming-soon instead of plant button',        (tester) async {      DebugClock.reset();
      DebugClock.shift(
          DateTime(2026, 9, 4, 7).difference(DateTime.now()));
      final provider = _buildProvider(
        clock: DebugClock.now,
        themePicker: () => SeedTheme.growth,
        seedTimeLoader: () async => '08:00',
      );
      await provider.ensureTodaySeed();

      await tester.pumpWidget(_wrap(provider));
      await tester.pumpAndSettle();

      expect(find.text('씨앗이 오는 중이에요'), findsOneWidget);
      expect(find.text('씨앗 심기'), findsNothing);
      // #203: 디버그에서는 대기 사유가 보인다.
      expect(find.text('아직 배달시간이 되지 않았어요!'), findsOneWidget);
    });

    test('debug time travel refreshes the gate (#203)', () async {
      DebugClock.reset();
      DebugClock.shift(
          DateTime(2026, 9, 4, 7).difference(DateTime.now()));
      final provider = _buildProvider(
        clock: DebugClock.now,
        themePicker: () => SeedTheme.growth,
        seedTimeLoader: () async => '08:00',
      );
      await provider.ensureTodaySeed();
      expect(provider.deliveryPending, isTrue);

      // 탭 재진입(refresh) 없이 +1시간만으로 게이트가 풀린다.
      await provider.debugAdvanceHours(2);
      expect(provider.deliveryPending, isFalse);
      expect(provider.todaySeed!.isLocked, isTrue);
    });

    test('debug reset clears harvests (#212)', () async {
      DebugClock.reset();
      DebugClock.shift(
          DateTime(2026, 9, 4, 9).difference(DateTime.now()));
      final provider = _buildProvider(
        clock: DebugClock.now,
        themePicker: () => SeedTheme.growth,
        seedTimeLoader: () async => '08:00',
      );
      // 수확 기록을 남긴 뒤 초기화하면 당일 씨앗을 바로 받을 수 있다.
      await provider.ensureTodaySeed();
      await provider.plantSeed();
      await provider.debugCompleteNow();
      await provider.ensureTodaySeed();
      await provider.saveReview(memo: '잘 살았다', fidelityScore: 5);

      await provider.debugResetAllSeeds();
      await provider.ensureTodaySeed();
      expect(provider.todaySeed!.isLocked, isTrue);
      expect(provider.deliveryPending, isFalse);
    });
  });
}
