import 'package:flutter/material.dart';
import 'package:malssi/core/theme/app_theme.dart';
import 'package:malssi/core/widgets/source_dialog.dart';
import 'package:malssi/core/widgets/explanation_toggle.dart';
import 'package:malssi/core/widgets/word_wrap.dart';

/// 열매 리뷰 카드 (별점 + 한줄 리뷰).
/// 메인(완성 열매 탭)과 보관(잔디 상세)에서 같은 카드를 쓴다.
/// 저장은 호출 측이 [onSave]로 주입한다 (작성 모드에서 필수).
/// 저장된 리뷰는 수확 당일까지만 수정할 수 있고, 날짜가 지나면 읽기 전용이다
/// (#48, #263).
class FruitReviewSheet extends StatefulWidget {
  const FruitReviewSheet({
    super.key,
    required this.quoteText,
    required this.author,
    required this.dateLabel,
    required this.imagePath,
    required this.initialMemo,
    required this.initialScore,
    this.reviewSummary,
    this.readOnly = false,
    this.onSave,
    // #123: 명언별 출처. 비어 있으면 출처 버튼을 숨긴다.
    this.source = '',
    // #216: 명언 해설. 비어 있으면 숨긴다.
    this.explanation = '',
  }) : assert(readOnly || onSave != null,
            '작성 모드에서는 onSave가 필요합니다.');

  final String quoteText;
  final String author;
  final String dateLabel;
  final String imagePath;
  final String initialMemo;
  final int initialScore;
  final String source;
  final String explanation;

  /// `true`면 별점·리뷰를 표시만 하고 입력 UI를 숨긴다.
  final Widget? reviewSummary;
  final bool readOnly;
  final Future<void> Function(
      {required String memo, required int fidelityScore})? onSave;

  @override
  State<FruitReviewSheet> createState() => _FruitReviewSheetState();
}

class _FruitReviewSheetState extends State<FruitReviewSheet> {
  late final TextEditingController _memoController;
  late int _score;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _memoController = TextEditingController(text: widget.initialMemo);
    _score = widget.initialScore;
  }

  @override
  void dispose() {
    _memoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      // #234: 빈 공간 터치 시 키보드를 내린다.
      // 탭 제스처만 처리하므로 스크롤과 충돌하지 않는다.
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        behavior: HitTestBehavior.translucent,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            Center(
              child: widget.imagePath.isEmpty
                  ? const Text('🌱', style: TextStyle(fontSize: 64))
                  : Image.asset(
                      widget.imagePath,
                      // #160: 150px 소스의 정수배(0.5x = 75)로 표시.
                      width: 75,
                      height: 75,
                      // #160: 도트 열매는 보간 없이 또렷하게.
                      filterQuality: FilterQuality.none,
                      errorBuilder: (_, __, ___) => const Text('🌱',
                          style: TextStyle(fontSize: 64)),
                    ),
            ),
            const SizedBox(height: 12),
            Text(
              widget.dateLabel,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Text(
              // #177: 단어 중간 줄바꿈 방지.
              '"${keepWordsTogether(widget.quoteText)}"',
              textAlign: TextAlign.center,
              style: AppTheme.quoteTextStyle(fontSize: 17)
                  .copyWith(color: colors.onSurface),
            ),
            const SizedBox(height: 6),
            Text(
              '— ${widget.author}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: colors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            // #216: 명언 해설. 비어 있으면 숨긴다.
            // #216 후속: 해설은 버튼으로 펼친다. 비어 있으면 버튼도 숨긴다.
            if (widget.explanation.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ExplanationToggle(
                  explanation: widget.explanation,
                  textStyle: TextStyle(
                    fontSize: 13,
                    height: 1.6,
                    color: colors.onSurfaceVariant,
                  ),
                  buttonColor: colors.onSurfaceVariant,
                ),
              ),
            if (widget.source.isNotEmpty)
              QuoteSourceButton(
                source: widget.source,
                color: colors.onSurfaceVariant,
              ),
            const SizedBox(height: 16),
            const Text('오늘의 점수', style: TextStyle(fontSize: 13)),
            // #223: 무엇을 평가하는지 돕는 도움말 (작성 모드에서만, 흐리게).
            if (!widget.readOnly)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '오늘 말씨를 얼마나 품고 살았나요?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            if (widget.reviewSummary != null) widget.reviewSummary!,
            if (widget.readOnly)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 1; i <= 5; i++)
                    Icon(
                      i <= _score ? Icons.star : Icons.star_border,
                      color: colors.primary,
                    ),
                ],
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      key: ValueKey('score-$i'),
                      icon: Icon(
                        i <= _score ? Icons.star : Icons.star_border,
                        color: colors.primary,
                      ),
                      onPressed: _saving
                          ? null
                          : () => setState(() => _score = i),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            const Text('오늘의 리뷰', style: TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            if (widget.readOnly)
              // #150: 내 리뷰가 명언과 구분되도록 카드로 감싼다.
              // 명언(가운데 정렬·인용 스타일)과 달리 왼쪽 정렬·중간 두께로 보여준다.
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                    horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: Text(
                  _memoController.text.isEmpty
                      ? '작성된 리뷰가 없어요'
                      : _memoController.text,
                  textAlign: TextAlign.left,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.6,
                    fontWeight: FontWeight.w600,
                    color: _memoController.text.isEmpty
                        ? colors.onSurfaceVariant
                        : colors.onSurface,
                  ),
                ),
              )
            else ...[
              TextField(
                controller: _memoController,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: '말씨와 함께 오늘을 돌아보세요.',
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _saving
                    ? null
                    : () async {
                        setState(() => _saving = true);
                        try {
                          await widget.onSave!(
                            memo: _memoController.text,
                            fidelityScore: _score,
                          );
                        } finally {
                          if (mounted) setState(() => _saving = false);
                        }
                        if (context.mounted) Navigator.of(context).pop();
                      },
                child: const Text('리뷰 저장하기'),
              ),
            ],
          ],
          ),
        ),
      ),
    );
  }
}
