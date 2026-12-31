import 'package:malssi/core/services/debug_clock.dart';
import 'package:malssi/core/services/history_store.dart';
import 'package:malssi/core/services/local_store.dart';
import 'package:malssi/features/archive/domain/fruit.dart';
import 'package:malssi/features/quote.dart';
import 'package:malssi/features/seed/domain/seed.dart';

abstract class FruitRepository {
  /// 씨앗 개봉 시 열매를 수확한다. 명언 텍스트/저자는 수확 시점 스냅샷이다.
  Future<Fruit> harvestFromSeed({required Seed seed, required Quote quote});

  Future<List<Fruit>> getFruits();

  /// 수확일 내림차순 스트림.
  Stream<List<Fruit>> getFruitsStream();

  /// 리뷰·점수를 저장한다. 점수는 0~5 (`0` = 미평가), 범위를 벗어나면 [ArgumentError].
  Future<Fruit> updateReview({
    required String fruitId,
    required String memo,
    required int fidelityScore,
  });

  /// 이월 만료 (#113): 오늘 이전에 수확된 미리뷰 열매를 폐기한다.
  /// 다음날 씨앗 도착까지 리뷰를 남기지 않으면 정원에 보관되지 않는다.
  /// 리뷰를 남긴 열매는 유지된다.
  Future<void> pruneUnreviewedBeforeToday();

  /// 디버그용: 저장소 시각을 [by]만큼 앞당긴다 (날짜 이동, #95).
  Future<void> debugShiftTime(Duration by);

  /// 디버그용: 모든 열매를 지운다 (처음부터 다시 테스트, #212).
  /// 로컬 저장소도 함께 비운다. 릴리즈 UI에서 호출하지 않는다.
  Future<void> debugReset();
}

/// 로컬 저장(`LocalStore`) 기반 인메모리 구현. 서버 동기화는 미계획.
class InMemoryFruitRepository implements FruitRepository {
  InMemoryFruitRepository({DateTime Function()? clock, this._store})
      : _clock = clock ?? DebugClock.now;

  DateTime Function() _clock;
  final List<Fruit> _fruits = [];

  /// 로컬 저장소 (#122). `null`이면 순수 인메모리로 동작한다 (테스트 기본값).
  final LocalStore? _store;

  static const _dateKeys = {'harvestedAt', 'reviewedAt'};

  late final _history = _store == null ? null : HistoryStore<Fruit>(
    _store, StoreKeys.fruits,
    (raw) => Fruit.fromMap(decodeDates(raw, _dateKeys)),
    (item) => item.id,
  );

  bool _loaded = false;

  Future<void> load() async {
    final items = await _history?.load();
    _loaded = true;
    if (items == null) return;
    _fruits
      ..clear()
      ..addAll(items);
  }

  Future<void> _persist() async {
    await _history?.save([
      for (final fruit in _fruits)
        encodeDates(fruit.toMap(), _dateKeys),
    ]);
  }

  @override
  Future<Fruit> harvestFromSeed(
      {required Seed seed, required Quote quote}) async {
    if (!_loaded && _store != null) await load();
    final fruit = Fruit(
      id: 'fruit-${seed.id}',
      seedId: seed.id,
      quoteId: quote.id,
      text: quote.text,
      author: quote.author,
      harvestedAt: _clock(),
      theme: quote.theme,
      source: quote.source,
      explanation: quote.explanation,
    );
    _fruits.add(fruit);
    await _persist();
    return fruit;
  }

  List<Fruit> _sortedDesc() {
    final sorted = List<Fruit>.of(_fruits)
      ..sort((a, b) => b.harvestedAt.compareTo(a.harvestedAt));
    return List.unmodifiable(sorted);
  }

  @override
  Future<List<Fruit>> getFruits() async => _sortedDesc();

  @override
  Stream<List<Fruit>> getFruitsStream() => Stream.value(_sortedDesc());

  @override
  Future<Fruit> updateReview({
    required String fruitId,
    required String memo,
    required int fidelityScore,
  }) async {
    if (fidelityScore < 0 || fidelityScore > 5) {
      throw ArgumentError(
          'fidelityScore must be 0..5: $fidelityScore');
    }
    final index = _fruits.indexWhere((f) => f.id == fruitId);
    if (index == -1) {
      throw StateError('Fruit not found: $fruitId');
    }
    final updated = _fruits[index]
        .copyWith(memo: memo, fidelityScore: fidelityScore,
        reviewedAt: _clock(), reviewEdited: _fruits[index].isReviewed);
    _fruits[index] = updated;
    await _persist();
    return updated;
  }

  @override
  Future<void> pruneUnreviewedBeforeToday() async {
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    _fruits.removeWhere((fruit) {
      if (fruit.isReviewed) return false;
      final harvested = fruit.harvestedAt;
      final day =
          DateTime(harvested.year, harvested.month, harvested.day);
      return day.isBefore(today);
    });
    await _persist();
  }

  @override
  Future<void> debugShiftTime(Duration by) async {
    final base = _clock;
    _clock = () => base().add(by);
  }

  @override
  Future<void> debugReset() async {
    _fruits.clear();
    await _persist();
  }
}
