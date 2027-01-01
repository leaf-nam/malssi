import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:upgrader/upgrader.dart';

/// 랜딩 자동 이동이 끝난 뒤 루트 Navigator에서 업데이트를 안내한다.
class UpdateGate extends StatefulWidget {
  const UpdateGate({
    super.key,
    required this.child,
    required this.router,
    this.enabled = true,
    this.upgrader,
  });

  final Widget child;
  final GoRouter router;
  final bool enabled;
  final StartupUpgrader? upgrader;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> {
  StartupUpgrader? _upgrader;

  @override
  void initState() {
    super.initState();
    if (widget.enabled) {
      widget.router.routerDelegate.addListener(_checkRoute);
      _checkRoute();
    }
  }

  void _checkRoute() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _upgrader != null) return;
      final delegate = widget.router.routerDelegate;
      final path = delegate.currentConfiguration.uri.path;
      if (path.isEmpty || path == '/landing' || path == '/onboarding') return;
      delegate.removeListener(_checkRoute);
      setState(() => _upgrader = widget.upgrader ?? StartupUpgrader());
    });
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_checkRoute);
    _upgrader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_upgrader != null)
          UpgradeAlert(
            navigatorKey: widget.router.routerDelegate.navigatorKey,
            upgrader: _upgrader!,
            showIgnore: false,
          ),
      ],
    );
  }
}

/// 기본 3일 대기 대신 실행마다 새 버전을 한 번만 안내한다 (#233).
class StartupUpgrader extends Upgrader {
  StartupUpgrader()
    : super(
        messages: MalssiUpgraderMessages(),
        debugLogging: kDebugMode,
        checkOnResume: false,
        durationUntilAlertAgain: Duration.zero,
      );

  bool _shown = false;

  @override
  bool shouldDisplayUpgrade() {
    if (_shown || !super.shouldDisplayUpgrade()) return false;
    _shown = true;
    return true;
  }
}

/// 한글 안내 문구 (#192). 기기 언어와 무관하게 항상 한글로 보여준다.
class MalssiUpgraderMessages extends UpgraderMessages {
  MalssiUpgraderMessages() : super(code: 'ko');

  @override
  String? message(UpgraderMessage messageKey) {
    if (languageCode == 'ko') {
      switch (messageKey) {
        case UpgraderMessage.body:
          return '{{appName}}의 새 버전이 있어요!';
        case UpgraderMessage.buttonTitleIgnore:
          return '무시하기';
        case UpgraderMessage.buttonTitleLater:
          return '나중에';
        case UpgraderMessage.buttonTitleUpdate:
          return '지금 업데이트';
        case UpgraderMessage.prompt:
          return '업데이트하시겠어요?';
        case UpgraderMessage.releaseNotes:
          return '새로운 내용';
        case UpgraderMessage.title:
          return '업데이트 안내';
      }
    }
    return super.message(messageKey);
  }
}
