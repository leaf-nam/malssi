import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:malssi/features/seed/domain/fertilizer_prompt.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:malssi/core/services/debug_clock.dart';
import 'package:malssi/core/services/debug_ui.dart';
import 'package:malssi/core/services/store_review_service.dart';
import 'package:malssi/core/theme/app_theme.dart';
import 'package:malssi/core/theme/theme_assets.dart';
import 'package:malssi/core/widgets/source_dialog.dart';
import 'package:malssi/core/widgets/explanation_toggle.dart';
import 'package:malssi/core/widgets/word_wrap.dart';
import 'package:malssi/features/archive/presentation/fruit_rain.dart';
import 'package:malssi/features/archive/domain/fruit.dart';
import 'package:malssi/features/archive/presentation/fruit_review_sheet.dart';
import 'package:malssi/features/quote.dart';
import 'package:malssi/features/seed/domain/seed.dart';
import 'package:malssi/features/seed/presentation/custom_quote_sheet.dart';
import 'package:malssi/features/seed/providers/seed_providers.dart';

/// 씨앗 탭 (메인). 매일 씨앗 1개 → 탭 1회 → 명언 공개.
/// 탭 진입 시마다 성장 상태를 갱신한다 (#62).
class SeedScreen extends StatefulWidget {
  const SeedScreen({super.key});

  @override
  State<SeedScreen> createState() => _SeedScreenState();
}

class _SeedScreenState extends State<SeedScreen> {
  @override
  void initState() {
    super.initState();
    // 진입 시 갱신: 앱 사용 중에도 단계 상승·완성 수확을 반영한다.
    // 빌드 중 notify 방지를 위해 첫 프레임 이후에 호출한다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<SeedProvider>().refreshGrowth();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SeedProvider>();

    return Scaffold(
      // 씨앗 탭(메인)은 모드와 무관하게 항상 니어블랙 고정 (#59).
      // 하단 바는 셸(`AppShellView`)이 상주로 들고 있다 (#79).
      backgroundColor: AppTheme.abyss,
      body: SafeArea(child: _buildBody(context, state)),
    );
  }

  void _openReview(
      BuildContext context, SeedProvider state, Fruit fruit) {
    // #263: 수확 당일에는 저장 후에도 수정할 수 있다.
    // 날짜가 지나면 읽기 전용이다 (#71).
    final readOnly = !fruit.isReviewEditableAt(DebugClock.now());
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => FruitReviewSheet(
        quoteText: fruit.text,
        author: fruit.author,
        dateLabel: fruit.harvestDateKey.replaceAll('-', '.'),
        imagePath: ThemeAssets.fruitImage(fruit.theme),
        initialMemo: fruit.memo,
        initialScore: fruit.fidelityScore,
        readOnly: readOnly,
        // #123: 명언별 출처를 리뷰 카드에서도 볼 수 있다.
        source: fruit.source,
        // #216: 명언 해설을 리뷰 카드에서도 볼 수 있다.
        explanation: fruit.explanation,
        onSave: readOnly
            ? null
            : ({required memo, required fidelityScore}) async {
                await state.saveReview(
                    memo: memo, fidelityScore: fidelityScore);
                // #153: 리뷰 저장 직후 스토어 별점을 유도한다
                // (별점 4~5, 통산 3회, 실패 무시).
                await StoreReviewService.instance
                    .maybeRequestReview(score: fidelityScore);
              },
      ),
    );
  }

  Widget _buildBody(BuildContext context, SeedProvider state) {
    if (state.isLoading && state.todaySeed == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final seed = state.todaySeed;
    if (state.errorMessage != null && seed == null) {
      return Center(child: Text('Error: ${state.errorMessage}'));
    }
    if (seed == null) {
      return const Center(child: Text('오늘의 씨앗을 준비할 수 없습니다.'));
    }
    final quote = state.revealedQuote;
    final fruit = state.completedFruit;
    if (seed.isComplete && quote != null) {
      return _OpenedQuote(
        quote: quote,
        fruit: fruit,
        onTapReview: fruit == null
            ? null
            : () => _openReview(context, state, fruit),
        isBusy: state.isLoading,
      );
    }
    if (seed.isGrowing) {
      // #46: 심자마자 명언을 먼저 보여주고, 그 아래에 성장 에셋을 그린다.
      return _GrowingSeed(
        seed: seed,
        quote: quote,
        isBusy: state.isLoading,
      );
    }
    // 구 `opened` 씨앗 호환: 명언이 있으면 공개 화면.
    if (seed.isOpened && quote != null) {
      return _OpenedQuote(
        quote: quote,
        fruit: fruit,
        onTapReview: fruit == null
            ? null
            : () => _openReview(context, state, fruit),
        isBusy: state.isLoading,
      );
    }
    // 14시 마감 (#147): 만료됐거나 마감된 locked 씨앗은 심기 화면을 보여주지 않는다.
    if (seed.status == SeedStatus.expired ||
        seed.isMissed(DebugClock.now())) {
      return _LockedSeed(
        seedDateKey: seed.dateKey,
        theme: seed.theme,
        isBusy: state.isLoading,
        isMissed: true,
      );
    }
    return _LockedSeed(
      seedDateKey: seed.dateKey,
      theme: seed.theme,
      isBusy: state.isLoading,
      // #196: 배달 대기 중이면 오는 중 문구 + 심기 버튼 숨김.
      deliveryPending: state.deliveryPending,
      // #203: 디버그에서 대기 사유를 보여준다.
      gateReason: state.deliveryGateReason,
    );
  }
}

class _LockedSeed extends StatelessWidget {
  const _LockedSeed({
    required this.seedDateKey,
    required this.theme,
    required this.isBusy,
    this.isMissed = false,
    this.deliveryPending = false,
    this.gateReason = '',
  });

  final String seedDateKey;
  final String theme;
  final bool isBusy;

  /// 14시 마감 여부 (#147). `true`면 심기 버튼을 비활성화하고 마감 안내를 보여준다.
  final bool isMissed;

  /// 배달 대기 여부 (#196). `true`면 오는 중 문구만 보여주고 심기 버튼을 숨긴다.
  final bool deliveryPending;

  /// 대기 사유 (#203, 디버그 표시용): `'delivery'` · `''`.
  final String gateReason;

  /// 자작 명언 작성 시트 (#129). 심은 뒤에는 같은 플로우로 자라난다.
  void _openCustomQuote(BuildContext context, String seedTheme) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CustomQuoteSheet(
        initialTheme: seedTheme,
        onPlant: ({
          required text,
          required author,
          required theme,
        }) =>
            context.read<SeedProvider>().plantSeedWithCustom(
                  text: text,
                  author: author,
                  theme: theme,
                ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 설정 탭의 런타임 스위치로 스크린샷용으로 가릴 수 있다.
    final showDebug = context.watch<DebugUiProvider>().showButtons;
    return Center(
      // #129: 직접 쓰기 버튼 추가로 내용이 길어질 수 있어 스크롤 허용.
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
            Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                color: AppTheme.ink800,
                border: Border.all(color: AppTheme.line),
                borderRadius: BorderRadius.circular(56),
              ),
              child: Center(
                child: _ThemeImage(
                  path: ThemeAssets.seedImage(theme),
                  // #160: 75px 소스의 정수배(1x)로 표시해 픽셀을 균일하게.
                  size: 75,
                  fallbackFontSize: 48,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              isMissed
                  ? '오늘의 씨앗이 마감되었어요'
                  // #196: 배달 시각 전·수확 쿨다운에는 오는 중 문구.
                  : deliveryPending
                      ? '씨앗이 오는 중이에요'
                      : '${ThemeAssets.labelOf(theme)} 씨앗이 도착했어요',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppTheme.paper,
              ),
            ),
            // #163: 날짜를 타이틀 아래 중앙 클러스터로 둔다 (위 eyebrow 배치 폐기).
            const SizedBox(height: 6),
            Text(
              seedDateKey,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.paperDim,
              ),
            ),
            // #161: 아직 심을 수 있을 때만 마감 안내를 보여준다.
            // 마감 후에는 위의 '마감되었어요' 문구가 그 역할을 한다.
            // #196: 배달 대기 중에는 마감 안내도 숨긴다 (오는 중 문구만).
            // #203: 디버그에서는 대기 사유를 함께 보여준다.
            if (!isMissed && !deliveryPending)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  '씨앗은 2시까지만 받을 수 있어요!',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppTheme.muted),
                ),
              ),
            if (deliveryPending && showDebug && gateReason.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: const Text(
                  '아직 배달시간이 되지 않았어요!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 11, color: AppTheme.muted),
                ),
              ),
            const SizedBox(height: 24),
            // 마감 후·배달 대기 중에는 심기 버튼을 보여주지 않는다 (문구만 남긴다).
            if (!isMissed && !deliveryPending)
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: isBusy
                      ? null
                      : () => context.read<SeedProvider>().plantSeed(),
                  child: isBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('씨앗 심기'),
                ),
              ),
            // #129: 자작 명언으로 심기 (심기 전 1회, 테마 직접 선택).
            if (!isMissed && !deliveryPending)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: isBusy
                        ? null
                        : () => _openCustomQuote(context, theme),
                    child: const Text('직접 쓰기'),
                  ),
                ),
              ),
            if (showDebug) ...[
              const SizedBox(height: 8),
              // 디버그용 현재 시각. 시간 이동 버튼의 효과를 눈으로 확인한다.
              // 만료 화면처럼 날짜가 안 바뀌어도 시각이 움직인 게 보인다.
              _DebugClockText(),
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: isBusy
                      ? null
                      : () => context
                          .read<SeedProvider>()
                          .debugAdvanceHours(1),
                  child: const Text('디버그: +1시간'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: isBusy
                      ? null
                      : () => context
                          .read<SeedProvider>()
                          .debugAdvanceDay(),
                  child: const Text('디버그: +1일'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: isBusy
                      ? null
                      : () => context
                          .read<SeedProvider>()
                          .debugResetAllSeeds(),
                  // 씨앗 전체 초기화 (디버그 전용, 하네스 §7).
                  child: const Text('디버그: 씨앗 초기화'),
                ),
              ),
            ],
          ],
          ),
        ),
      ),
    );
  }
}

/// 명언 + 저자 블록. 성장/완성 화면에서 재사용한다.
/// 잠금 상태 명언 노출(후속)에도 그대로 얹을 수 있도록 분리했다 (#51).
/// 출처가 비어 있지 않으면 저자 오른쪽 구석에 작게 출처 버튼을 보여준다 (#123).
class _QuoteBlock extends StatelessWidget {
  const _QuoteBlock({required this.quote});

  final Quote quote;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          // #177: 단어 중간 줄바꿈 방지 (원문은 저장소에서 그대로 둔다).
          '"${keepWordsTogether(quote.text)}"',
          textAlign: TextAlign.center,
          // #252: 길이에 따라 자동 축소 (짧은 명언의 임팩트는 유지).
          style: AppTheme.quoteTextStyle(
              fontSize: quoteFontSizeFor(quote.text)),
        ),
        const SizedBox(height: 16),
        Text(
          '— ${quote.author}',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 11,
            color: AppTheme.paper,
          ),
        ),
        // #216: 명언 해설. 무조건 보여주지 않고 버튼으로 펼친다.
        // 비어 있으면 버튼도 숨긴다.
        if (quote.explanation.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: ExplanationToggle(
              explanation: quote.explanation,
              textStyle: const TextStyle(
                fontSize: 13,
                height: 1.6,
                color: AppTheme.paperDim,
              ),
              buttonColor: AppTheme.muted,
            ),
          ),
        if (quote.source.isNotEmpty)
          QuoteSourceButton(
            source: quote.source,
            color: AppTheme.muted,
          ),
      ],
    );
  }
}

/// 타이머 표기 (#138). `1시간 23분` → `01:23` (`HH:MM`, 2자리 고정).
/// 1분 미만은 올림해서 `00:01`로 보여준다 (0으로 떨어지는 순간은
/// 완성 단계라 호출자가 완성 문구를 보여준다).
/// 0 이하면 `''` (호출자가 숨긴다).
String formatGrowthTimer(Duration remaining) {
  if (remaining <= Duration.zero) return '';
  final minutes = (remaining.inSeconds + 59) ~/ 60;
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return '${hours.toString().padLeft(2, '0')}:'
      '${rest.toString().padLeft(2, '0')}';
}

/// 명언 길이에 따른 본문 글자 크기 (#252).
/// 시스템 글씨 최대(1.2x, #201)에서도 번들 최장 82자 명언이 화면을
/// 과점유하지 않게 길수록 작게 그린다. 짧은 명언의 임팩트(26)는 유지한다.
double quoteFontSizeFor(String text) {
  final length = text.length;
  if (length > 60) return 18;
  if (length > 40) return 22;
  return 26;
}

/// 다음 성장까지 남은시간 표시 (#138). 30초마다 다시 계산한다.
/// 성장 에셋 아래에 두며 (에셋 영역 자체에는 문구를 두지 않는다, #57),
/// `다음 성장까지` 라벨(기존 폰트 유지) + 씨앗 UI 수준의 큰 타이머로 보여준다.
/// 최종 단계(완성 임박)에서는 타이머 대신 `열매가 완성되었어요` 문구만 남긴다.
class _GrowthCountdown extends StatefulWidget {
  const _GrowthCountdown({required this.seed});

  final Seed seed;

  @override
  State<_GrowthCountdown> createState() => _GrowthCountdownState();
}

class _GrowthCountdownState extends State<_GrowthCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.seed.isGrowing) return const SizedBox.shrink();
    // 공용 시계 기준이라 디버그 시간 이동(+1시간/+1일)에도 함께 당겨진다 (#115).
    final timer = formatGrowthTimer(
      widget.seed.timeUntilNextStage(DebugClock.now()),
    );
    // 완성 임박: 문구만 남긴다.
    if (timer.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text(
          '열매가 완성되었어요',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: AppTheme.muted),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            '다음 성장까지',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: AppTheme.muted),
          ),
        ),
        Text(
          timer,
          textAlign: TextAlign.center,
          // Galmuri 숫자는 monospace(1자=1em)라 40px → 너비 200.
          // 일반 폰 화면의 씨앗 너비와 같은 수준으로 맞춘다 (#138 개선).
          // 중앙 타이머는 더 두껍게 (Bold 에셋, #163).
          style: AppTheme.quoteTextStyle(fontSize: 40)
              .copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

/// 성장 중 에셋 (#154). 단계 전환은 크로스페이드로 보여주고,
/// 자라는 동안에는 심장 맥박처럼 두 번 쿵쾅이고 쉬는 확대/축소를 반복한다.
/// 하단 중앙 고정이라 흙은 가만있고 이음매가 없다 (#208).
/// - 진입 시 이미 단계가 올라가 있으면 이전 단계부터 보여주고 현재로 넘어간다.
/// - 맥박은 단일 반복 컨트롤러이며 `dispose`에서 해제한다 (저전력).
/// - 테스트에서는 [debugStill]로 흔들림을 멈춘다.
///   무한 반복은 `pumpAndSettle`이 끝나지 않으므로
///   `ArchiveScreen.debugToday`와 같은 테스트 고정 패턴을 쓴다.
class GrowthStageImage extends StatefulWidget {
  const GrowthStageImage({super.key, required this.path, this.seedKey = ''});

  final String path;

  /// 씨앗 구분키 (날짜키, #207). 진입 시 변화 보여주기는 같은 씨앗일 때만
  /// 동작한다. 날짜가 바뀌면 전날 그림이 잠깐 보였다 사라지는 플래시가
  /// 생기므로, 키가 다르면 이전 경로를 보여주지 않는다.
  final String seedKey;

  /// 테스트 고정: `true`면 흔들림을 멈추고 0도로 둔다.
  static bool debugStill = false;

  /// 마지막 표시 경로 (진입 시 변화 감지용). 테스트 격리용으로 초기화한다.
  static String _lastPath = '';

  /// 마지막 씨앗 키 (날짜 변경 플래시 방지용, #207).
  static String _lastSeedKey = '';

  /// 테스트 간 정적 캐시를 비운다.
  static void debugReset() {
    _lastPath = '';
    _lastSeedKey = '';
  }

  /// 흔들림 주기 (#208). 심장 맥박처럼 두 번 쿵쾅이고 쉰다.
  /// #217 후속: 두근거림이 빠르다는 피드백이라 1200 → 1500ms로 연장.
  static const swayPeriod = Duration(milliseconds: 1500);

  /// 맥박 파형: 1.0 → 1.045 → 1.0 → 1.028 → 1.0 (두근두근 + 휴지기).
  static final TweenSequence<double> pulseTween = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 1.0, end: 1.045)
          .chain(CurveTween(curve: Curves.easeOut)),
      weight: 12,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 1.045, end: 1.0)
          .chain(CurveTween(curve: Curves.easeInOut)),
      weight: 12,
    ),
    TweenSequenceItem(
      tween:
          Tween(begin: 1.0, end: 1.028).chain(CurveTween(curve: Curves.easeOut)),
      weight: 10,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 1.028, end: 1.0)
          .chain(CurveTween(curve: Curves.easeInOut)),
      weight: 86,
    ),
  ]);

  /// 단계 전환 크로스페이드 길이.
  static const fadeDuration = Duration(milliseconds: 450);

  @override
  State<GrowthStageImage> createState() => _GrowthStageImageState();
}

class _GrowthStageImageState extends State<GrowthStageImage>
    with SingleTickerProviderStateMixin {
  late String _displayPath;
  late final AnimationController _sway;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    // 진입 시 변화가 있으면 이전 단계부터 보여준다.
    // 단 날짜가 바뀐 씨앗이면 전날 그림을 보여주지 않는다 (#207).
    final last = GrowthStageImage._lastPath;
    final sameSeed = widget.seedKey.isNotEmpty &&
        widget.seedKey == GrowthStageImage._lastSeedKey;
    _displayPath =
        last.isNotEmpty && last != widget.path && sameSeed
            ? last
            : widget.path;
    GrowthStageImage._lastPath = widget.path;
    GrowthStageImage._lastSeedKey = widget.seedKey;
    _sway = AnimationController(
      vsync: this,
      duration: GrowthStageImage.swayPeriod,
    );
    _pulse = GrowthStageImage.pulseTween.animate(_sway);
    if (!GrowthStageImage.debugStill) _sway.repeat();
    if (_displayPath != widget.path) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _displayPath = widget.path);
      });
    }
  }

  @override
  void didUpdateWidget(GrowthStageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    GrowthStageImage._lastSeedKey = widget.seedKey;
    if (widget.path != oldWidget.path && widget.path != _displayPath) {
      setState(() => _displayPath = widget.path);
      GrowthStageImage._lastPath = widget.path;
    }
  }

  @override
  void dispose() {
    _sway.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 정사각 박스로 고정한다 (#208).
    // 성장 이미지 크기에 맞춰진다 (최대 150).
    return AspectRatio(
      aspectRatio: 1,
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (_, __) {
          final s = _pulse.value;
          return Transform(
            // 하단 중앙 고정 확대/축소: 흙은 가만있고 전체가 두근거린다.
            transform: Matrix4.diagonal3Values(s, s, 1),
            alignment: Alignment.bottomCenter,
            // #160: 변형 중에도 보간 없이 또렷하게.
            filterQuality: FilterQuality.none,
            child: AnimatedSwitcher(
              duration: GrowthStageImage.fadeDuration,
              transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation, child: child),
              child: _ContainImage(
                key: ValueKey(_displayPath),
                path: _displayPath,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 영역에 맞춰 들어가는 테마 이미지. 에셋이 없거나 로드에 실패하면 🌱를 보여준다.
class _ContainImage extends StatelessWidget {
  const _ContainImage({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    if (path.isEmpty) {
      return const Text('🌱', style: TextStyle(fontSize: 64));
    }
    return Image.asset(
      path,
      fit: BoxFit.contain,
      // #160: 도트 에셋은 보간 없이 또렷하게 (기본 medium 필터는 번짐).
      filterQuality: FilterQuality.none,
      errorBuilder: (_, __, ___) =>
          const Text('🌱', style: TextStyle(fontSize: 64)),
    );
  }
}

/// 성장 중 화면. 명언(위)·남은시간(가운데)·성장 에셋(아래) 순서다 (#163).
/// 남은시간을 화면 중앙에 두어 한눈에 들어오게 한다.
/// 디버그에서만 빨리감기 버튼.
class _GrowingSeed extends StatelessWidget {
  const _GrowingSeed({
    required this.seed,
    required this.quote,
    required this.isBusy,
  });

  final Seed seed;

  /// 심을 때 확정한 명언. 없으면(구 데이터) 성장 표시만 보여준다.
  final Quote? quote;
  final bool isBusy;

  void _openFertilizer(BuildContext context, Quote quote) {
    final provider = context.read<SeedProvider>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FertilizerSheet(
        quote: quote,
        onApply: provider.applyFertilizer,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final quote = this.quote;
    final showDebug = context.watch<DebugUiProvider>().showButtons;
    final stage = seed.growthStageAt(DebugClock.now());
    final canFertilize = seed.isGrowing &&
        stage < Seed.maxGrowthStage &&
        !seed.hasFertilizedAt(stage);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 명언 + 저자 (위).
        Expanded(
          flex: 1,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: quote == null
                  ? const SizedBox.shrink()
                  : _QuoteBlock(quote: quote),
            ),
          ),
        ),
        // 남은시간: 화면 가운데. 라벨 + 큰 타이머, 완성 임박 시 문구만 (#138).
        _GrowthCountdown(seed: seed),
        // 비료 주기 (#264): 단계마다 1회, 성장을 1시간 앞당긴다.
        // 비료를 주기 전에 명언을 다시 보여 주는 확인 시트를 거친다.
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Center(
            child: canFertilize
                ? TextButton.icon(
                    key: const ValueKey('fertilizer-button'),
                    onPressed: isBusy || quote == null
                        ? null
                        : () => _openFertilizer(context, quote),
                    icon: const Icon(Icons.eco_outlined, size: 16),
                    label: const Text('비료 주기 · 1시간 단축'),
                  )
                : seed.hasFertilizedAt(stage)
                    ? const Text(
                        '이번 단계 비료를 주었어요 · 1시간 단축',
                        style: TextStyle(fontSize: 11, color: AppTheme.muted),
                      )
                    : const SizedBox.shrink(),
          ),
        ),
        // #191: 심겨진 씨앗 종류 (성장 중에도 확인). 미등록 테마는 기본 문구.
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            seed.theme.isEmpty
                ? '오늘의 씨앗이 자라는 중이에요'
                : '${ThemeAssets.labelOf(seed.theme)} 씨앗이 자라는 중이에요',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: AppTheme.muted),
          ),
        ),
        // 성장 에셋 (아래, 1.2x 확대분 반영, #138 개선).
        // 형태만 보여주고 문구·도트는 두지 않는다 (#57).
        Expanded(
          flex: 1,
          child: Center(
            // #160: 170px 소스의 정수배로 표시해 픽셀을 균일하게.
            // #217 후속: 성장 에셋이 크다는 피드백이라 170 → 150으로 축소
            // (4x 고해상도 에셋 그대로, 표시만 축소).
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150, maxHeight: 150),
              // #154: 단계 전환 크로스페이드 + 흔들림.
              // #207: 날짜 변경 플래시 방지용 씨앗 키 전달.
              child: GrowthStageImage(
                path: ThemeAssets.growthImage(
                    seed.theme, seed.growthStage),
                seedKey: seed.dateKey,
              ),
            ),
          ),
        ),
        if (showDebug) ...[
          _DebugClockText(),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Center(
              // #95: 날짜 이동까지 들어가므로 줄바꿈 가능하게 Wrap.
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: isBusy
                        ? null
                        : () => context
                            .read<SeedProvider>()
                            .debugAdvanceOneStage(),
                    child: const Text('디버그: +1단계'),
                  ),
                  OutlinedButton(
                    onPressed: isBusy
                        ? null
                        : () => context
                            .read<SeedProvider>()
                            .debugCompleteNow(),
                    child: const Text('디버그: 열매 만들기'),
                  ),
                  // #115: 공용 시계를 미뤄 전체 플로우를 검증한다.
                  OutlinedButton(
                    onPressed: isBusy
                        ? null
                        : () => context
                            .read<SeedProvider>()
                            .debugAdvanceHours(1),
                    child: const Text('디버그: +1시간'),
                  ),
                  OutlinedButton(
                    onPressed: isBusy
                        ? null
                        : () => context
                            .read<SeedProvider>()
                            .debugAdvanceDay(),
                    child: const Text('디버그: +1일'),
                  ),
                  // 씨앗 전체 초기화 (디버그 전용, 하네스 §7).
                  OutlinedButton(
                    onPressed: isBusy
                        ? null
                        : () => context
                            .read<SeedProvider>()
                            .debugResetAllSeeds(),
                    child: const Text('디버그: 씨앗 초기화'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// 비료 주기 확인 시트 (#264, #271).
/// 비료를 주기 전에 오늘의 명언을 한 번 더 읽고 마음에 새기도록 한다.
/// `빈칸 채우기` 또는 `음성 녹음` 중 하나를 완료해야 비료를 줄 수 있다.
/// 단계마다 1회, 이번 단계 성장을 1시간 앞당긴다.
class _FertilizerSheet extends StatefulWidget {
  const _FertilizerSheet({required this.quote, required this.onApply});

  final Quote quote;
  final Future<void> Function() onApply;

  @override
  State<_FertilizerSheet> createState() => _FertilizerSheetState();
}

enum _FertilizerMethod { typing, voice }

class _FertilizerSheetState extends State<_FertilizerSheet> {
  final _typingController = TextEditingController();
  final _recorder = AudioRecorder();
  AudioPlayer? _player;
  bool _playing = false;

  Future<void> _togglePlayback() async {
    final path = _recordPath;
    if (path == null || _recordBusy) return;
    setState(() {
      _recordBusy = true;
      _recordError = null;
    });
    try {
      final player = _player ??= AudioPlayer()
        ..onPlayerComplete.listen((_) {
          if (mounted) setState(() => _playing = false);
        });
      if (_playing) {
        await player.stop();
      } else {
        await player.play(DeviceFileSource(path));
      }
      if (mounted) setState(() => _playing = !_playing);
    } catch (_) {
      if (mounted) setState(() => _recordError = '녹음을 재생하지 못했어요.');
    } finally {
      if (mounted) setState(() => _recordBusy = false);
    }
  }

  _FertilizerMethod _method = _FertilizerMethod.typing;
  bool _saving = false;
  bool _recording = false;
  bool _recorded = false;
  bool _recordBusy = false;
  String? _recordPath;
  String? _recordError;

  late final _prompt = FertilizerPrompt(widget.quote.text);
  bool _showOriginal = false;

  bool get _typingMatches => _prompt.matches(_typingController.text);

  bool get _reflectionDone => switch (_method) {
        _FertilizerMethod.typing => _typingMatches,
        _FertilizerMethod.voice => _recorded,
      };

  bool get _canApply => _reflectionDone && !_saving && !_recordBusy;

  @override
  void initState() {
    super.initState();
    _typingController.addListener(_onTypingChanged);
  }

  void _onTypingChanged() {
    if (_method == _FertilizerMethod.typing) setState(() {});
  }

  Future<void> _startRecording() async {
    if (_recordBusy || _recording) return;
    setState(() {
      _recordBusy = true;
      _recordError = null;
    });
    try {
      final allowed = await _recorder.hasPermission();
      if (!allowed) {
        if (mounted) {
          setState(() {
            _recordError = '마이크 권한이 필요해요. 빈칸 채우기로 진행할 수 있어요.';
          });
        }
        return;
      }
      await _deleteRecording();
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/malssi-fertilizer-${DateTime.now().millisecondsSinceEpoch}.m4a';
      if (!mounted) return;
      _recordPath = path;
      await _recorder.start(const RecordConfig(), path: path);
      if (!mounted) return;
      setState(() {
        _recording = true;
        _recorded = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _recordError = '녹음을 시작하지 못했어요. 빈칸 채우기로 진행할 수 있어요.';
        });
      }
    } finally {
      if (mounted) setState(() => _recordBusy = false);
    }
  }

  Future<void> _stopRecording() async {
    if (_recordBusy || !_recording) return;
    setState(() {
      _recordBusy = true;
      _recordError = null;
    });
    try {
      final path = await _recorder.stop();
      if (!mounted) return;
      setState(() {
        _recording = false;
        _recorded = path != null;
        _recordPath = path ?? _recordPath;
        if (!_recorded) {
          _recordError = '녹음이 너무 짧았어요. 다시 시도해 주세요.';
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _recording = false;
          _recordError = '녹음을 마치지 못했어요. 다시 시도해 주세요.';
        });
      }
    } finally {
      if (mounted) setState(() => _recordBusy = false);
    }
  }

  Future<void> _deleteRecording() async {
    final path = _recordPath;
    _recordPath = null;
    _recorded = false;
    final player = _player;
    _player = null;
    _playing = false;
    try {
      await player?.dispose();
    } catch (_) {
      // 재생 해제에 실패해도 임시 파일 삭제를 시도한다.
    }
    if (path == null) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // 임시 파일 삭제 실패는 기능을 막지 않는다.
    }
  }

  Future<void> _discardRecording() async {
    if (_recording) {
      try {
        await _recorder.cancel();
      } catch (_) {}
    }
    await _deleteRecording();
  }

  @override
  void dispose() {
    _typingController
      ..removeListener(_onTypingChanged)
      ..dispose();
    unawaited(_discardRecording().whenComplete(_recorder.dispose));
    super.dispose();
  }

  Future<void> _apply() async {
    if (!_canApply) return;
    setState(() => _saving = true);
    try {
      await widget.onApply();
      await _discardRecording();
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final typing = _method == _FertilizerMethod.typing;
    return Padding(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 20,
        bottom: bottomInset + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '비료 주기',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '비료를 주기 전에 오늘의 말씨를 한 번 더 읽어보세요.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              '"${keepWordsTogether(typing && !_showOriginal && !_typingMatches ? _prompt.masked : widget.quote.text)}"',
              textAlign: TextAlign.center,
              style: AppTheme.quoteTextStyle(
                fontSize: quoteFontSizeFor(widget.quote.text),
              ).copyWith(color: colors.onSurface),
            ),
            const SizedBox(height: 12),
            Text(
              '— ${widget.quote.author}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.primary,
              ),
            ),
            const SizedBox(height: 20),
            SegmentedButton<_FertilizerMethod>(
              segments: const [
                ButtonSegment(
                  value: _FertilizerMethod.typing,
                  label: Text('빈칸 채우기'),
                  icon: Icon(Icons.keyboard_alt_outlined, size: 18),
                ),
                ButtonSegment(
                  value: _FertilizerMethod.voice,
                  label: Text('음성 녹음'),
                  icon: Icon(Icons.mic_none, size: 18),
                ),
              ],
              selected: {_method},
              onSelectionChanged: _saving || _recordBusy || _recording || _playing
                  ? null
                  : (selected) {
                      setState(() => _method = selected.first);
                    },
            ),
            const SizedBox(height: 16),
            if (typing) ...[
              if (!_typingMatches)
                TextButton(
                  onPressed: () => setState(() => _showOriginal = !_showOriginal),
                  child: Text(_showOriginal ? '빈칸 다시 보기' : '원문 보기'),
                ),
              TextField(
                key: const ValueKey('fertilizer-typing-field'),
                controller: _typingController,
                enabled: !_saving,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: _prompt.answers.length == 1
                      ? '빈칸에 들어갈 말을 적어보세요.'
                      : '빈칸 두 곳을 순서대로 적어보세요.',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  helperText: '공백·문장부호는 달라도 괜찮아요.',
                  errorText: _typingController.text.trim().runes.length >= _prompt.answers.join().runes.length && !_typingMatches
                      ? '빈칸에 들어갈 말을 다시 확인해 주세요.'
                      : null,
                ),
              ),
              if (_typingMatches)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '빈칸을 모두 채웠어요.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: colors.primary),
                  ),
                ),
            ] else ...[
              Text(
                _recorded
                    ? '녹음 완료! 비료를 줄 수 있어요.'
                    : _recording
                        ? '명언을 소리 내어 읽어보세요.'
                        : '명언을 소리 내어 읽고 녹음해 주세요.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: _recorded ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('fertilizer-record-button'),
                onPressed: _saving || _recordBusy
                    ? null
                    : _recording
                        ? _stopRecording
                        : _startRecording,
                icon: Icon(
                  _recording ? Icons.stop_circle_outlined : Icons.mic_none,
                  size: 18,
                ),
                label: Text(
                  _recordBusy
                      ? '처리 중...'
                      : _recording
                          ? '녹음 중지'
                          : _recorded
                              ? '다시 녹음'
                              : '녹음 시작',
                ),
              ),
              if (_recorded)
                TextButton.icon(
                  key: const ValueKey('fertilizer-playback'),
                  onPressed: _saving || _recordBusy ? null : _togglePlayback,
                  icon: Icon(_playing ? Icons.stop : Icons.play_arrow),
                  label: Text(_playing ? '재생 중지' : '다시 듣기'),
                ),
              if (_recordError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _recordError!,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: colors.error),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                '녹음은 비료를 준 뒤 바로 삭제되고 저장되지 않아요.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 20),
            Text(
              '이번 단계의 성장이 1시간 빨라져요.\n'
              '단계마다 한 번씩 비료를 줄 수 있어요.\n'
              '다음 단계까지 1시간 미만이면 다음 단계를 2시간으로 시작해요.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              key: const ValueKey('fertilizer-confirm'),
              onPressed: _canApply ? _apply : null,
              child: Text(_saving ? '비료 주는 중...' : '비료 주기 · 1시간 단축'),
            ),
            TextButton(
              onPressed: _saving
                  ? null
                  : () async {
                      await _discardRecording();
                      if (context.mounted) Navigator.of(context).pop();
                    },
              child: const Text('그만두기'),
            ),
          ],
        ),
      ),
    );
  }
}

class _OpenedQuote extends StatefulWidget {
  const _OpenedQuote({
    required this.quote,
    required this.fruit,
    required this.onTapReview,
    required this.isBusy,
  });

  final Quote quote;
  final Fruit? fruit;
  final VoidCallback? onTapReview;
  final bool isBusy;

  @override
  State<_OpenedQuote> createState() => _OpenedQuoteState();
}

/// 완성 화면 상태 (#210). 미리뷰 열매는 열매 비 + 팝으로 축하하고,
/// 리뷰를 남긴 열매는 조용히 보여준다.
/// 10분 같은 시간 기준 대신 리뷰 여부를 기준으로 삼는다:
/// 못 본 이벤트(미리뷰)는 들어올 때마다 축하하고, 처리된(리뷰) 열매는 조용하다.
class _OpenedQuoteState extends State<_OpenedQuote>
    with SingleTickerProviderStateMixin {
  /// 열매 비 지속 시간 (짧은 버스트).
  static const rainDuration = Duration(seconds: 3);

  late final AnimationController _pop;
  late final Animation<double> _popScale;
  Timer? _rainTimer;
  bool _raining = false;

  /// 축하 대상: 리뷰를 남기지 않은 열매 (#210).
  bool get _celebrate => widget.fruit?.isReviewed == false;

  @override
  void initState() {
    super.initState();
    _pop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _popScale = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(parent: _pop, curve: Curves.easeOutBack),
    );
    _maybeCelebrate();
  }

  @override
  void didUpdateWidget(_OpenedQuote oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 다른 열매로 바뀌면 처음부터 축하하고, 리뷰를 마치면 조용해진다.
    if (widget.fruit?.id != oldWidget.fruit?.id ||
        widget.fruit?.isReviewed == true) {
      _maybeCelebrate();
    }
  }

  /// 미리뷰면 팝 + 비를 시작한다. 리뷰 완료면 정적 표시.
  /// 비는 테스트 고정 시 띄우지 않는다 (`pumpAndSettle` 무한 틱 방지).
  void _maybeCelebrate() {
    _rainTimer?.cancel();
    _raining = false;
    if (!_celebrate) {
      _pop.value = 1;
      return;
    }
    _pop.forward(from: 0);
    if (!GrowthStageImage.debugStill) {
      _raining = true;
      _rainTimer = Timer(rainDuration, () {
        if (mounted) setState(() => _raining = false);
      });
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    _rainTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fruit = widget.fruit;
    final showDebug = context.watch<DebugUiProvider>().showButtons;
    return GestureDetector(
      onTap: widget.onTapReview,
      child: Stack(
        children: [
          Positioned.fill(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 명언 + 저자: 나머지 2/3.
                Expanded(
                  flex: 2,
                  child: Center(
                    child: SingleChildScrollView(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 32),
                      child: _QuoteBlock(quote: widget.quote),
                    ),
                  ),
                ),
                // 완성 열매: 화면의 1/3 (#51).
                if (fruit != null)
                  Expanded(
                    flex: 1,
                    child: Center(
                      // #160: 150px 소스의 정수배로 표시한다.
                      // #217: 완성 열매는 큰 사이즈(2x = 300)도 괜찮다는
                      // 판단이라 유지 (4x 고해상도 에셋 그대로).
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                            maxWidth: 300, maxHeight: 300),
                          child: AnimatedBuilder(
                          animation: _popScale,
                          builder: (_, child) {
                            final s = _popScale.value;
                            return Transform(
                              key: const ValueKey('harvest-pop'),
                              transform:
                                  Matrix4.diagonal3Values(s, s, 1),
                              alignment: Alignment.center,
                              // #160: 변형 중에도 보간 없이 또렷하게.
                              filterQuality: FilterQuality.none,
                              child: child,
                            );
                          },
                          child: _ContainImage(
                            path:
                                ThemeAssets.fruitImage(fruit.theme),
                          ),
                        ),
                      ),
                    ),
                  ),
          // #191: 심겨진 씨앗 종류 (완성 열매 테마). 미등록 테마는 숨긴다.
          if (fruit != null && fruit.theme.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(
                  top: 8, bottom: widget.onTapReview == null ? 20 : 2),
              child: Text(
                '${ThemeAssets.labelOf(fruit.theme)} 열매',
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 11, color: AppTheme.muted),
              ),
            ),
          if (widget.onTapReview != null) ...[
            // #153: 미리뷰 열매 별점·리뷰 유도 배너.
            // 리뷰를 남겨야 정원에 심어지므로(#65) 완성 화면에서 유도한다.
            // 수확 당일에는 수정 안내, 날짜가 지나면 보기 안내로 바뀐다
            // (#263, #71).
            // 탭 처리는 바깥 GestureDetector가 담당한다 (중복 시트 방지).
            if (fruit?.isReviewed == true)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 20),
                child: Text(
                  fruit!.isReviewEditableAt(DebugClock.now())
                      ? '눌러서 오늘의 리뷰 수정하기'
                      : '눌러서 오늘의 리뷰 보기',
                  textAlign: TextAlign.center,
                  style:
                      const TextStyle(fontSize: 11, color: AppTheme.muted),
                ),
              )
            else
              Padding(
                key: const ValueKey('review-nudge'),
                padding: const EdgeInsets.only(
                    left: 48, right: 48, top: 8, bottom: 20),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    border:
                        Border.all(color: AppTheme.goldDim, width: 1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.star,
                          size: 14, color: AppTheme.gold),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          // #177: 단어 중간 줄바꿈 방지.
                          keepWordsTogether('리뷰를 남기면 정원에 심어져요'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 12, color: AppTheme.gold),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          // #109: 완성 상태에서도 날짜를 옮길 수 있어야 다음 날 씨앗을 볼 수 있다.
          // #115: 공용 시계를 미뤄 전체 플로우를 검증한다.
          if (showDebug) ...[
            _DebugClockText(),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Center(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: widget.isBusy
                          ? null
                          : () => context
                              .read<SeedProvider>()
                              .debugAdvanceHours(1),
                      child: const Text('디버그: +1시간'),
                    ),
                    OutlinedButton(
                      onPressed: widget.isBusy
                          ? null
                          : () => context
                              .read<SeedProvider>()
                              .debugAdvanceDay(),
                      child: const Text('디버그: +1일'),
                    ),
                    // 씨앗 전체 초기화 (디버그 전용, 하네스 §7).
                    OutlinedButton(
                      onPressed: widget.isBusy
                          ? null
                          : () => context
                              .read<SeedProvider>()
                              .debugResetAllSeeds(),
                      child: const Text('디버그: 씨앗 초기화'),
                    ),
                  ],
                ),
              ),
            ),
          ],
                ],
              ),
            ),
          // #210: 수확 직후 3초 열매 비 버스트 (내용 가리지 않게 무시 통과).
          if (_raining && fruit != null)
            Positioned.fill(
              child: IgnorePointer(
                child: FruitRain(
                  imagePath: ThemeAssets.fruitImage(fruit.theme),
                  opacity: 0.45,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 디버그용 현재 시각 표시. 시간 이동 버튼의 효과를 눈으로 확인한다.
/// `SeedProvider`가 매번 `notifyListeners`하므로 버튼을 누를 때마다
/// 최신 시각으로 다시 그려진다.
class _DebugClockText extends StatelessWidget {
  // const로 쓰면 부모 rebuild 때 build가 다시 돌지 않아 시각이 멈춘다.
  // ignore: prefer_const_constructors_in_immutables
  _DebugClockText();

  @override
  Widget build(BuildContext context) {
    final now = DebugClock.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    final h = now.hour.toString().padLeft(2, '0');
    final min = now.minute.toString().padLeft(2, '0');
    final offsetHours = DebugClock.offset.inHours;
    final suffix =
        offsetHours == 0 ? '' : ' (${offsetHours > 0 ? '+' : ''}$offsetHours h)';
    return Text(
      '⏰ $m-$d $h:$min$suffix',
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 11, color: AppTheme.muted),
    );
  }
}

/// 테마 이미지. 에셋이 없거나 로드에 실패하면 [fallbackFontSize] 크기의 🌱를 보여준다.
class _ThemeImage extends StatelessWidget {
  const _ThemeImage({
    required this.path,
    required this.size,
    required this.fallbackFontSize,
  });

  final String path;
  final double size;
  final double fallbackFontSize;

  @override
  Widget build(BuildContext context) {
    if (path.isEmpty) {
      return Text('🌱', style: TextStyle(fontSize: fallbackFontSize));
    }
    return Image.asset(
      path,
      width: size,
      height: size,
      // #160: 도트 에셋은 보간 없이 또렷하게.
      filterQuality: FilterQuality.none,
      errorBuilder: (_, __, ___) =>
          Text('🌱', style: TextStyle(fontSize: fallbackFontSize)),
    );
  }
}
