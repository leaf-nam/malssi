# 말씨 스토어 배포 운영 절차

## 실행 조건

[Store release](../../.github/workflows/store-release.yml)는 GitHub 저장소 변수
`STORE_RELEASE_ENABLED`가 정확히 `true`일 때만 배포한다. 기본값은 꺼짐이다.
동일 저장소의 `release/X.Y.Z` → `main` PR을 개발자가 머지한 경우에만 실행한다.
PR을 닫거나 브랜치에 직접 푸시해도 심사를 요청하지 않는다. 수동 실행은 검증 전용이다.

| 단계 | 실행 내용 |
| --- | --- |
| 기능 PR → release | 자동화 자체 테스트, Fastlane 로딩, Flutter 분석과 테스트 |
| 릴리스 PR → main | 위 검사와 함께 버전, 빌드 번호, 스토어 문구 검사 |
| 배포 활성화 후 릴리스 머지 | 동일 검사 후 운영 설정 형식 확인, 머지 SHA에 vX.Y.Z 태그 생성 |
| Google Play | 업로드 키로 AAB 서명, 한국어 변경 내역과 함께 production 트랙에 전량 출시 심사 요청 |
| App Store | Xcode Cloud 태그 빌드 대기, 한국어 출시노트 등록, 심사 요청과 승인 후 자동 출시 설정 |
| 결과 | 두 제출이 성공하면 GitHub Release 발행. 성공·실패 여부를 Gmail로 발송 |

심사 제출 성공은 공개 완료를 의미하지 않는다. Google Play의 관리형 게시가 켜져 있으면
승인 후 콘솔에서 별도 게시가 필요하다. 각 플랫폼은 독립적으로 처리하므로 한쪽이 실패해도 다른 쪽은 출시될 수 있다.

## 최초 설정

1. GitHub Settings → Environments에서 `store-production`의 배포 허용 브랜치를
   `main` 하나로 제한한다. 저장소 Actions 변수 `STORE_RELEASE_ENABLED`는 `false`로 둔다.
2. Google Play Console에서 기존 앱 `com.leaf.malssi`에 대한 출시 권한을 서비스 계정에 부여하고
   Google Play Android Developer API를 사용하도록 설정한다. 기존 업로드 키를 사용한다.
3. Xcode Cloud에서 전용 워크플로를 만든다. Git 태그 `v*` 생성 시 Runner 스킴으로 iOS Archive를
   한 번 실행하고 TestFlight 및 App Store용으로 업로드한다. 내부 테스트 전용 빌드는 사용하지 않는다.
   앱과 MalssiWidget 서명, 앱 그룹, 빌드 번호 시작값을 확인한다. 해당 워크플로 UUID를
   `store-production` 환경 변수 `XCODE_WORKFLOW_ID`에 설정한다.
   기존 main 자동 업로드가 있으면 같은 버전이 중복 업로드되지 않도록 조정한다.
4. App Store Connect에서 이 앱의 빌드 조회와 심사 제출이 가능한 팀 API 키를 준비한다.
   계약, 수출 규정, 개인정보, 심사 연락처, 한국어 현지화 등 콘솔 필수 정보를 먼저 완료한다.
5. 아래 값을 `store-production`의 **환경 시크릿**으로 등록한다. Base64는 줄바꿈 없이 입력한다.
   원본을 채팅, 저장소, 워크플로 로그에 넣지 않는다.

| 이름 | 값 |
| --- | --- |
| UPLOAD_KEYSTORE_BASE64 | 기존 Android 업로드 JKS의 Base64 |
| ANDROID_KEY_PROPERTIES_BASE64 | 줄마다 storeFile=upload-keystore.jks, keyAlias, storePassword, keyPassword 값을 넣은 Java properties 파일의 Base64. 로컬 절대 경로 제외 |
| PLAY_SERVICE_ACCOUNT_JSON | Google 서비스 계정 JSON 전체 |
| ASC_ISSUER_ID | Apple 팀 API 발급자 UUID |
| ASC_KEY_ID | Apple API 키 ID |
| ASC_KEY_P8_BASE64 | Apple .p8 키의 Base64 |
| RELEASE_EMAIL | 결과를 발신하고 수신할 Gmail 주소 |
| GMAIL_APP_PASSWORD | 해당 계정에서 발급한 SMTP용 앱 비밀번호. 일반 로그인 비밀번호 사용 금지 |

6. 개발자가 실제 제출을 원할 때만 저장소 변수 `STORE_RELEASE_ENABLED`를 `true`로 변경한다.
   꺼진 상태에서 이미 머지한 PR에는 소급 적용되지 않는다. 스위치를 꺼도 이미 시작된 심사는 취소되지 않는다.

## 릴리스 준비 및 검증

- `pubspec.yaml`의 버전과 Android 빌드 번호를 모두 이전 main보다 높인다.
  iOS 빌드 번호는 Xcode Cloud가 업로드한 실제 값을 사용한다.
- `docs/releases/X.Y.Z.md`에는 공통 코드 블록 하나 또는 Play, App Store 순서로 두 개를 넣는다.
  첫 줄에 버전을 포함한다. 공통 문구와 Play 문구는 500자, Apple 전용은 4,000자 이내다.
- Flutter 3.47.2와 Ruby 4.0 기준이다. Flutter 변경 시 Actions와 ios/ci_scripts/ci_post_clone.sh를 함께 갱신한다.
- 아래 명령은 스토어에 접속하거나 제출하지 않는다. 릴리스 브랜치에서 실행한다.

```sh
bundle install
bundle exec fastlane lanes
python3 -m unittest discover -s tool/release
ruby tool/release/cloud_test.rb
RELEASE_BRANCH=$(git branch --show-current) BASE_SHA=$(git rev-parse origin/main) python3 tool/release/prepare.py
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
```

## 장애 대응

- 새 릴리스는 직전 제출 결과를 확인한 뒤 진행한다. 태그와 머지 SHA가 다르면 중지하고 원인을 조사한다. 태그를 강제로 이동하지 않는다.
- Android가 실패하면 Play Console의 버전 코드와 심사 상태를 먼저 확인한다. 이미 업로드된 코드는 재사용하지 않는다.
- iOS는 지정한 워크플로의 태그, 앱 ID, 버전, 처리 상태가 일치하는 아카이브만 사용한다.
  최대 90회, 1분 간격으로 조회한다. 시간 초과 시 Xcode Cloud와 App Store Connect를 먼저 확인한다.
- 양쪽 콘솔을 확인한 후 GitHub Actions에서 실패한 작업만 재실행한다. 한쪽이 성공한 경우 전체 재실행을 피한다.
  제출은 됐지만 결과 확인만 실패했다면 재제출하지 말고 누락된 GitHub Release나 알림만 처리한다.
- 메일 실패 시 Actions 실행 화면을 확인한다. 배포 단계 전의 인증 형식 검사는 API 권한이나 서명 유효성까지 보증하지 않는다.

[Google Play 제출 옵션](https://docs.fastlane.tools/actions/upload_to_play_store/) ·
[App Store 제출 옵션](https://docs.fastlane.tools/actions/upload_to_app_store/) ·
[Xcode Cloud 빌드 목록](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-ciworkflows-_id_-buildruns)
