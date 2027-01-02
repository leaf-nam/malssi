# 말씨 스토어 배포 운영 절차

## 실행 조건

[Store release](../../.github/workflows/store-release.yml)는 GitHub 저장소 변수
`STORE_RELEASE_ENABLED`가 정확히 `true`일 때만 배포한다. 변수가 없으면 배포하지 않는다.
PR 이벤트는 검증 전용이다. 배포는 `main` push에서 실행하며, GitHub API로
해당 SHA와 일치하는 동일 저장소의 `release/X.Y.Z` → `main` 머지 PR을 확인한다.
운영 환경은 `main`만 허용한다. PR 참조를 허용 목록에 추가하지 않는다.
PR을 닫거나 브랜치에 직접 푸시해도 심사를 요청하지 않는다. 수동 실행은 검증 전용이다.

| 단계 | 실행 내용 |
| --- | --- |
| 기능 PR → release | 자동화 자체 테스트, Fastlane 로딩, Flutter 분석과 테스트 |
| 릴리스 PR → main | 위 검사와 함께 버전, 빌드 번호, 스토어 문구 검사 |
| 배포 활성화 후 릴리스 머지 | 동일 검사 후 머지 SHA에 vX.Y.Z 태그 생성, 두 플랫폼 병렬 실행 |
| Google Play | 업로드 키로 AAB 서명, 한국어 변경 내역과 함께 production 트랙에 전량 출시 심사 요청 |
| App Store | 동일 커밋의 Xcode Cloud 실행을 확인하고 필요하면 태그로 시작한다. 처리된 iOS 빌드와 한국어 출시노트로 심사를 요청하고 승인 후 자동 출시를 설정한다. |
| 결과 | 두 스토어 제출 성공 후 GitHub Release를 발행한다. 실행 결과는 GitHub Actions에서 확인한다. |

한쪽이 실패해도 다른 쪽은 계속 진행한다. 알림은 GitHub, Play Console, App Store Connect에서 확인한다.
Google Play의 관리형 게시가 켜져 있으면 승인 후 콘솔에서 별도 게시가 필요하다.

## 최초 설정

1. GitHub Settings → Environments에서 `store-production`의 배포 허용 브랜치를
   `main` 하나로 제한한다. 설정 중에는 저장소 Actions 변수 `STORE_RELEASE_ENABLED`를 `false`로 둔다.
2. Google Play Console에서 기존 앱 `com.leaf.malssi`의 프로덕션 출시 권한을 서비스 계정에 부여하고
   Google Play Android Developer API를 활성화한다. 등록된 업로드 키를 사용한다.
3. 아래 여섯 가지 값을 `store-production` 환경 시크릿으로 등록한다. Base64 값은 한 줄로 입력한다.
   비밀값을 채팅, 저장소, 워크플로 로그에 넣지 않는다.

| 이름 | 값 |
| --- | --- |
| UPLOAD_KEYSTORE_BASE64 | Android 업로드 JKS의 Base64 |
| ANDROID_KEY_PROPERTIES_BASE64 | storeFile=upload-keystore.jks, keyAlias, storePassword, keyPassword를 한 줄에 하나씩 넣은 Java properties 파일의 Base64 |
| PLAY_SERVICE_ACCOUNT_JSON | Google 서비스 계정 JSON 전체 |
| ASC_KEY_ID | Apple 팀 API 키 ID |
| ASC_ISSUER_ID | Apple 팀 발급자 UUID |
| ASC_KEY_P8_BASE64 | Apple .p8 키 Base64 |

4. `store-production` 환경 변수 `XCODE_WORKFLOW_ID`에는 말씨 저장소의 Default 워크플로 UUID를 설정한다.
   Default 시작 조건에는 수동 태그 접두사 `v`를 포함한다. Apple API로 수정할 때는 기존 시작 조건도 함께 보낸다.
   Runner iOS 아카이브는 App Store 제출이 가능하도록 설정한다. 앱 ID와 버전이 일치하고 처리에 성공한
   빌드만 선택한다. 기존 main 자동 빌드가 같은 SHA로 감지되면 재사용한다.
5. Apple이 수출 규정 응답을 요구하면 App Store Connect에서 직접 처리하거나, 개발자가 비면제 암호화
   미사용을 확인한 버전에 한해 환경 변수 `IOS_EXEMPT_VERSION`을 해당 버전 문자열로 설정한다.
   이전 버전의 판단을 다음 버전으로 자동 승계하지 않는다.
6. 개발자가 실제 제출을 승인한 경우에만 저장소 변수 `STORE_RELEASE_ENABLED`를 `true`로 변경한다.
   이미 머지한 PR은 자동으로 재실행되지 않는다. 스위치를 꺼도 시작된 심사는 취소되지 않는다.

## 릴리스 준비 및 검증

- `pubspec.yaml`의 버전과 Android 빌드 번호를 모두 이전 main보다 높인다.
  iOS 빌드 번호는 Xcode Cloud에서 관리한다.
- `docs/releases/X.Y.Z.md`에는 공통 코드 블록 하나 또는 Play, App Store 순서로 두 개를 넣는다.
  첫 줄에 버전을 포함한다. Play는 500자, App Store는 4,000자 이내다. 블록이 하나면 두 스토어가 공유한다.
- Flutter 3.47.2와 Ruby 4.0 기준이다. Flutter 변경 시 Actions와 ios/ci_scripts/ci_post_clone.sh를 함께 갱신한다.
- 아래 명령은 스토어에 접속하거나 제출하지 않는다. 릴리스 브랜치에서 실행한다.

```sh
bundle install
bundle exec fastlane lanes
ruby tool/release/cloud_test.rb
ruby tool/release/apple_lane_test.rb
python3 -m unittest discover -s tool/release
RELEASE_BRANCH=$(git branch --show-current) BASE_SHA=$(git rev-parse origin/main) python3 tool/release/prepare.py
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
```

## 장애 대응

- Apple에서 태그가 보일 때까지 약 5분, 빌드 처리 완료까지 약 90분 대기한다.
  시간 초과 시 Xcode Cloud 빌드와 App Store Connect의 심사 상태를 먼저 확인한다.
  이미 심사 대기 중이거나 심사 중인 버전은 재제출하지 않는다.
- 1.1.4는 이미 Play 제출과 GitHub Release 발행이 끝났다. #283의 첫 통합 때만
  이전 main과 v1.1.4가 모두 `5e136de`이고 위젯 수정본과 iOS 소스가 일치하면
  `v1.1.4-ios.1` 태그의 빌드만 제출한다. 빌드 33은 제외한다.
- 그 외에는 태그가 이미 있으면 새 실행은 중단된다. 태그 생성 후 실패하면 해당 실행에서 실패한 작업만 재실행한다.
  전체 재실행이나 태그 삭제로 다시 제출하지 않는다.

- 새 릴리스는 직전 제출 결과를 확인한 뒤 진행한다. 태그와 머지 SHA가 다르면 중지하고 원인을 조사한다. 태그를 강제로 이동하지 않는다.
- Android가 실패하면 Play Console에서 버전 코드와 심사 상태를 확인한다. 이미 업로드된 코드는 재사용하지 않는다.
- GitHub Actions에서 실패한 작업만 재실행한다. 이미 제출했다면 누락된 GitHub Release만 처리한다.
- 사전 검사는 인증 정보 형식을 확인한다. 앱 조회 성공만으로 프로덕션 출시 권한까지 확인할 수는 없다.

[Google Play 제출 옵션](https://docs.fastlane.tools/actions/upload_to_play_store/) · [Apple 빌드 요청](https://developer.apple.com/documentation/appstoreconnectapi/post-v1-cibuildruns) · [App Store 심사 제출](https://docs.fastlane.tools/actions/upload_to_app_store/)
