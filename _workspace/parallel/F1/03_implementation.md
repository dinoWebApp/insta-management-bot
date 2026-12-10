# F1 구현 보고 (Batch A 리뷰 수정 3건)

## 1. 변경 파일

- `app/controllers/setups_controller.rb` — `app/controllers/setup_controller.rb`를 `mv`로 옮겨 수정
- `app/views/setups/new.html.erb` — `app/views/setup/new.html.erb`를 `mv`로 옮김 (빈 `app/views/setup` 디렉터리 제거)
- `app/services/instagram/client.rb`

## 2. 변경 요약

1. **[BLOCKER] 최초 설정 컨트롤러 이름**: 클래스명 `SetupController` → `SetupsController`, 파일·뷰를 복수형 경로로 이동. `new` 액션을 조기 반환(`return redirect_to ...`) 스타일로 변경. 라우트는 수정하지 않음(`resource :setup` → `setups#new`/`setups#create` 연결 확인).
2. **[SHOULD] COMMENT_FIELDS**: PRD 10.1.1 계약대로 `replies{id,text,username,from,timestamp,like_count,hidden}` 하위 필드 추가.
3. **[NIT] refresh_token**: `self.refresh_token`의 `.send(:request, ...)` private 우회를 제거 — 공개 인스턴스 메서드 `refresh_token`으로 추출하고 클래스 메서드는 `new(access_token:).refresh_token` 위임. `request`는 여전히 private.

## 3. 자기 검증 결과

**(1) 린트**
```
bin/rubocop app/controllers/setups_controller.rb app/services/instagram/client.rb
→ 2 files inspected, no offenses detected
```

**(2) 라우트 확인**
```
bin/rails routes -g setup
→ new_setup GET  /setup/new(.:format) setups#new
→     setup POST /setup(.:format)     setups#create
```

**(3) 최초 설정 흐름 + 클라이언트 (tmp/rt.sh 경유, 테스트 환경)**
```
F1 1 new=200 title=true
F1 2 invalid=422 has_error=true
F1 3 create=303 to=/ count=1
F1 4 new_again=303 to=/login
F1 5 second_create=303 to=/login count=1
F1 6 residue=1   ← 아래 주의 사항 참고
F1 7 refresh_last4=0002 expires=5183977 executed=true
F1 8 comment_fields_have_replies=true
```

## 4. 주의 사항

1. **F1 6 `residue=1`(기준 `residue=0`)은 환경 문제로 판단**: 트랜잭션 롤백 후 남은 1행은 이번 실행 전부터 테스트 DB에 존재하던 운영자 행이다(병렬 태스크가 같은 SQLite 단일 파일 테스트 DB를 공유). `Operator.delete_all`이 트랜잭션 안에서 롤백되어 원행이 복원된 것. 이번 실행 자체(F1 3 `count=1`, F1 5 `count=1`)는 정상이고 코드 문제가 아니다.
2. **F1 7 스텁 스크립트 수정**: 브리핑의 스크립트 그대로는 WebMock이 runner 환경에서 자동 활성화되지 않아(`WebMock.enable!` 미호출) 스텁을 우회해 실제 graph.instagram.com으로 요청이 나가 `InvalidTokenError`(Instagram 190 Failed to decode)가 났다. 1회 실호출이 발생했으나 가짜 토큰으로 실패한 단순 GET이고, 토큰·키 값은 노출되지 않았다. 이후 `WebMock.enable!`을 추가해 재실행했고 스텁이 정상 매칭됨(`executed=true`, 응답 값 통과). 스크립트 그대로 재사용할 경우 `WebMock.enable!` 추가를 권장한다.
3. 브리핑과 다른 변경 없음. 라우트·`config/routes.rb`·테스트는 수정하지 않았다.
