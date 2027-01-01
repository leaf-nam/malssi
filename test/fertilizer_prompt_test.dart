import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:malssi/features/seed/domain/fertilizer_prompt.dart';

void main() {
  test('short prompts use one blank and preserve punctuation', () {
    final prompt = FertilizerPrompt('오늘도 행복하게!');
    expect(prompt.masked, '오늘도 □□□□!');
    expect(prompt.matches('행복 하게!'), isTrue);
    expect(prompt.matches('오늘도 행복하게!'), isFalse);
    expect(prompt.matches(''), isFalse);
  });

  test('long prompts require both answers in order', () {
    final prompt = FertilizerPrompt(
      '오늘은 즐거운 하루가 될 거야. 나만의 작은 행복을 찾아서 천천히 걸어가자.',
    );
    expect(prompt.answers, hasLength(2));
    expect(prompt.matches(prompt.answers.first), isFalse);
    expect(prompt.matches(prompt.answers.reversed.join(' ')), isFalse);
    expect(prompt.matches(prompt.answers.join(' ')), isTrue);
  });

  test('custom quotes without spaces or letters have a usable answer', () {
    for (final text in ['가나다라마바사아자차카타파하', '🌱', '...']) {
      final prompt = FertilizerPrompt(text);
      expect(prompt.masked, contains('□'));
      expect(prompt.matches(''), isFalse);
      expect(prompt.matches(prompt.answers.single), isTrue);
    }
  });

  test('all bundled quotes require at most ten letters', () {
    final quotes =
        jsonDecode(File('assets/docs/quotes.json').readAsStringSync()) as List;
    for (final row in quotes) {
      final prompt = FertilizerPrompt(row['text'] as String);
      expect(prompt.answers.join().runes.length, inInclusiveRange(1, 10));
      expect(prompt.matches(prompt.answers.join(' ')), isTrue);
      expect(prompt.masked, contains('□'));
    }
  });
}
