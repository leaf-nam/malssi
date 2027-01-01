/// 짧은 문장은 한 곳, 40자 이상은 최대 두 곳을 가린다.
/// 입력 부담을 줄이기 위해 한 빈칸은 최대 다섯 글자로 제한한다.
class FertilizerPrompt {
  const FertilizerPrompt._(this.masked, this.answers);
  final String masked;
  final List<String> answers;

  factory FertilizerPrompt(String text) {
    final words = RegExp(
      r'[\p{L}\p{M}\p{N}]+',
      unicode: true,
    ).allMatches(text).toList();
    if (words.isEmpty) {
      final first = String.fromCharCode(
        text.runes.firstWhere(
          (r) => String.fromCharCode(r).trim().isNotEmpty,
          orElse: () => 0x2e,
        ),
      );
      return FertilizerPrompt._(text.replaceFirst(first, '□'), [first]);
    }

    // 한 글자 조사와 지나치게 긴 어절보다 2~5글자 어절을 우선한다.
    int priority(RegExpMatch word) {
      final size = word[0]!.runes.length;
      return size > 5 ? 1 : size;
    }

    words.sort((a, b) {
      final order = priority(b).compareTo(priority(a));
      return order == 0 ? a.start.compareTo(b.start) : order;
    });
    final chosen = [words.first];
    if (text.runes.length >= 40) {
      for (final next in words.skip(1)) {
        if (priority(next) >= 2 &&
            next[0] != words.first[0] &&
            (next.start - words.first.start).abs() >= 8) {
          chosen.add(next);
          break;
        }
      }
    }
    chosen.sort((a, b) => a.start.compareTo(b.start));
    final answers = [
      for (final word in chosen) String.fromCharCodes(word[0]!.runes.take(5)),
    ];
    var masked = text;
    for (var i = chosen.length - 1; i >= 0; i--) {
      final start = chosen[i].start;
      masked = masked.replaceRange(
        start,
        start + answers[i].length,
        '□' * answers[i].runes.length,
      );
    }
    return FertilizerPrompt._(masked, List.unmodifiable(answers));
  }

  bool matches(String input) {
    if (input.trim().isEmpty) return false;
    final expected = normalizeFertilizerText(answers.join());
    if (expected.isEmpty) return input.trim() == answers.single;
    return normalizeFertilizerText(input) == expected;
  }
}

/// 빈칸 비교용 정규화 (#271).
/// 공백·줄바꿈·따옴표·문장부호 차이는 무시하고 글자만 비교한다.
String normalizeFertilizerText(String value) {
  return value
      .toLowerCase()
      .replaceAll(RegExp(r'[\s\u00A0]'), '')
      .replaceAll(RegExp(r'''["'“”‘’.,!?…·:;\-—–()\[\]{}<>《》「」『』]'''), '');
}
