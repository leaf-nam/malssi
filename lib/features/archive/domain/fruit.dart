import 'package:malssi/core/services/model_date.dart';

class Fruit {
  final String id;
  final String seedId;
  final String quoteId;
  final String text;
  final String author;
  final DateTime harvestedAt;
  final DateTime? reviewedAt;
  final bool reviewEdited;

  /// 수확 시점의 테마 스냅샷 (`SeedTheme` 값 중 1개, 미분류는 `''`).
  final String theme;

  /// 그날의 리뷰. 미작성은 `''`.
  final String memo;

  /// 그날의 점수 (0~5, `0` = 미평가).
  final int fidelityScore;

  /// 수확 시점의 출처 스냅샷 (`Quote.source` 복사, #123).
  /// 비어 있으면 출처 버튼을 노출하지 않는다.
  final String source;

  /// 수확 시점의 해설 스냅샷 (`Quote.explanation` 복사, #216).
  /// 비어 있으면 해설을 노출하지 않는다.
  final String explanation;

  const Fruit({
    required this.id,
    required this.seedId,
    required this.quoteId,
    required this.text,
    required this.author,
    required this.harvestedAt,
    this.reviewedAt,
    this.reviewEdited = false,
    this.theme = '',
    this.memo = '',
    this.fidelityScore = 0,
    this.source = '',
    this.explanation = '',
  });

  factory Fruit.fromMap(Map<String, dynamic> map) {
    return Fruit(
      id: map['id'] ?? '',
      seedId: map['seedId'] ?? '',
      quoteId: map['quoteId'] ?? '',
      text: map['text'] ?? '',
      author: map['author'] ?? '',
      harvestedAt:
          modelDate(map['harvestedAt']) ?? modelDate(map['seedId']) ?? DateTime.now(),
      reviewedAt: modelDate(map['reviewedAt']),
      reviewEdited: map['reviewEdited'] == true,
      theme: map['theme'] ?? '',
      memo: map['memo'] ?? '',
      fidelityScore: map['fidelityScore'] ?? 0,
      source: map['source'] ?? '',
      explanation: map['explanation'] ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'seedId': seedId,
      'quoteId': quoteId,
      'text': text,
      'author': author,
      'harvestedAt': harvestedAt,
      'reviewedAt': reviewedAt,
      'reviewEdited': reviewEdited,
      'theme': theme,
      'memo': memo,
      'fidelityScore': fidelityScore,
      'source': source,
      'explanation': explanation,
    };
  }

  Fruit copyWith({
    String? id,
    String? seedId,
    String? quoteId,
    String? text,
    String? author,
    DateTime? harvestedAt,
    DateTime? reviewedAt,
    bool? reviewEdited,
    String? theme,
    String? memo,
    int? fidelityScore,
    String? source,
    String? explanation,
  }) {
    return Fruit(
      id: id ?? this.id,
      seedId: seedId ?? this.seedId,
      quoteId: quoteId ?? this.quoteId,
      text: text ?? this.text,
      author: author ?? this.author,
      harvestedAt: harvestedAt ?? this.harvestedAt,
      reviewedAt: reviewedAt ?? this.reviewedAt,
      reviewEdited: reviewEdited ?? this.reviewEdited,
      theme: theme ?? this.theme,
      memo: memo ?? this.memo,
      fidelityScore: fidelityScore ?? this.fidelityScore,
      source: source ?? this.source,
      explanation: explanation ?? this.explanation,
    );
  }

  /// 수확일 날짜키 (`'YYYY-MM-DD'`). 잔디 그리드의 칸 키로 사용한다.
  String get harvestDateKey {
    final m = harvestedAt.month.toString().padLeft(2, '0');
    final d = harvestedAt.day.toString().padLeft(2, '0');
    return '${harvestedAt.year}-$m-$d';
  }

  /// 리뷰 작성 여부. 잔디는 리뷰를 남긴 열매만 심어진다 (#65).
  /// 별점(1~5) 또는 한줄 리뷰 둘 중 하나라도 있으면 작성됨으로 본다.
  bool get isReviewed => memo.isNotEmpty || fidelityScore > 0;

  /// 수확 당일에는 저장한 리뷰도 수정할 수 있다 (#263).
  /// [now]와 수확일이 같으면 `true`, 날짜가 지나면 `false`.
  bool isReviewEditableAt(DateTime now) {
    return harvestedAt.year == now.year &&
        harvestedAt.month == now.month &&
        harvestedAt.day == now.day;
  }
}
