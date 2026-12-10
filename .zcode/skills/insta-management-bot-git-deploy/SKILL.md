---
name: insta-management-bot-git-deploy
description: "인스타 댓글 봇 Git 배포 스킬. 품질 게이트 통과 후 사용자의 명시적 요청으로 커밋·푸시·PR 생성을 진행하고, Kamal 프로덕션 배포 절차를 안내한다. 'git 배포', '커밋', '푸시', 'push', 'PR 생성', '배포', 'kamal 배포' 요청 시에만 사용한다."
---

# 인스타 댓글 봇 Git 배포

## 이 스킬의 목적

인스타 댓글 봇 변경 사항을 품질 게이트와 민감 파일 검사를 거친 뒤 커밋·푸시하고, 별도 요청이 있을 때 Kamal 프로덕션 배포까지 절차화한다. 이 서비스는 Instagram 액세스 토큰과 Z.ai API 키를 다루고 계정주인 명의로 공개 댓글을 발송하므로, 비밀값 유출 방지와 게이트 통과를 우선한다.

## 사용 시점 — 명시적 요청만

- 기본 개발 파이프라인(오케스트레이터)이 이 스킬을 자동으로 실행하지 않는다. 오케스트레이터의 Phase 9는 커밋·푸시를 하지 않고 이 스킬로 진행할 수 있음만 안내한다.
- "커밋해줘", "푸시", "배포"처럼 **사용자가 명시적으로 요청했을 때만** 실행한다. 개발 작업 승인을 커밋·푸시 승인으로 갈음하지 않고, 커밋 대상과 푸시·배포 여부를 다시 확인한다.

## 커밋·푸시 절차

1. **상태 확인**
   ```bash
   git status --short && git branch --show-current
   ```
   `main` 브랜치에 직접 커밋할 때는 사용자에게 확인한다. 기능 작업은 브랜치를 권장한다.

2. **민감 파일 검사 (차단 목록)** — 커밋 예정 목록(`git status --short`, `git diff --cached --name-only`)에 아래가 있으면 커밋을 중단하고 사용자에게 보고한다.
   - `config/master.key`, `config/credentials/*.key`, `.env*`
   - 인증서·키 파일(`*.pem`, `*.p12`, `*.jks`)
   - `storage/*.sqlite3*`, `log/`, `tmp/`
   - `.kamal/secrets`는 시크릿 값이 아니라 변수 참조인지 확인한다. `config/credentials.yml.enc`(암호화됨)은 커밋할 수 있다.

3. **시크릿 값 검색** — Instagram 액세스 토큰·Z.ai API 키 값이 코드·테스트 픽스처·하네스 산출물(`_workspace/`, `.zcode/progress.json`)·커밋 메시지에 평문으로 없는지 확인한다(SEC-004). 발견하면 커밋하지 않고 보고한다.

4. **품질 게이트 (전 구간 통과 필수)**
   ```bash
   bin/rubocop && bin/brakeman && bin/rails test
   ```
   푸시 전에는 GitHub CI(`scan_ruby`, `scan_js`) 실패 예방을 위해 `bin/bundler-audit`과 `bin/importmap audit`도 실행한다. 실패하면 커밋할 수 없다 — 오류를 보고하고 중단한다.

5. **커밋** — 논리 단위로 나누어 커밋하고, 메시지에 변경 요약과 관련 Rule ID를 적는다.

6. **푸시** — `git push origin {브랜치}`. PR 워크플로를 쓰면 브랜치를 푸시한 뒤 PR 생성을 안내한다.

## Kamal 프로덕션 배포 (별도 요청·별도 승인)

전제: 커밋·푸시 완료, 작업 디렉터리 clean, 사용자의 명시 승인. 기준은 `ARCHITECTURE_CONVENTION.md` §12다.

1. **배포 전 확인** (§12.9)
   - `bin/ci` 통과(RuboCop 0 에러 + Brakeman 0 경고 + 테스트)
   - 커밋 완료 — Kamal 버전 태그는 git HEAD SHA이므로 미커밋 변경은 이전 이미지 재배포로 이어진다
   - `bin/kamal config` 통과(YAML 파스·role·registry 검증)
   - Tailscale 연결 확인(배포 PC → 서버 SSH), 서버의 레지스트리·cloudflared 가동 확인(`docker ps`)
   - `config/deploy.yml`의 잡 운영 방식이 아키텍처 규약 §11.3와 일치하는지 확인한다(`SOLID_QUEUE_IN_PUMA: true` 유지, `job:` role은 주석 상태). 서버 주소·레지스트리·프록시 값이 Rails 생성 상태의 예시값이면 실제 값으로 채웠는지 사용자에게 확인한다
   - SQLite 볼륨 백업 상태 확인
2. **실행** — 최초 1회는 `bin/kamal setup`, 이후에는 `bin/kamal deploy`(무중단: 새 컨테이너 기동 → 헬스체크 → 프록시 전환). 로그를 모니터링한다.
3. **배포 후 확인** — 헬스체크(`/up`), `bin/kamal app details`로 컨테이너 상태, `bin/kamal logs -f`로 부트 로그 확인.
4. **실패 시** — `bin/kamal rollback [버전]`으로 이전 버전으로 돌리고 사용자에게 보고한다. 롤백은 코드만 되돌리며 DB 마이그레이션은 되돌리지 않는다.

## 안전 장치 요약

- 게이트 미통과 → 커밋·배포 불가
- 민감 파일·시크릿 평문 → 무조건 차단
- `main` 직접 커밋·프로덕션 배포 → 사용자 확인 필수
- **배포는 되돌리기 어려운 작업** — 항상 사용자 승인 후 실행한다
