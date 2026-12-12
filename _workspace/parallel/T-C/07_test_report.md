# T-C 테스트 보고 — Batch C 기반 계약 테스트(모델·클라이언트)

## 실행 결과
- 명령: `RAILS_ENV=test tmp/rt.sh bin/rails test test/models/instagram_reply_test.rb test/services/instagram/client_test.rb`
- **50 runs, 119 assertions, 0 failures, 0 errors, 0 skips**
- RuboCop(2개 테스트 파일): no offenses

## 추가한 테스트

### test/models/instagram_reply_test.rb (신규, 15개)
| 테스트 | Rule ID |
|---|---|
| STATUS·FAILURE_KINDS·MODES 상수 계약 | 11.3 |
| 생성 기본값(status=pending, generation_count=1) | 11.3 |
| text·mode 필수, status·failure_kind 포함 검증 | 11.3 |
| `.active`는 pending·posting·posted만 | GEN-011 |
| mark_posting!(at: 키워드) | RPL-007 |
| mark_posted!(답글 id·posted_at 기록, posting 없이도 가능) | RPL-007·11.3 |
| mark_failed! → mark_posting! 재복귀(분류 이력 유지) | 11.3 |
| mark_failed! FAILURE_KINDS 밖 ArgumentError | 11.3 |
| mark_hold!·mark_rejected! 사유 기록 | GEN-004·RPL-011 |
| mark_deleted! (posted → deleted) | RPL-013 |
| 전이 메서드 키워드 전용 인자 — 위치 인자 호출은 ArgumentError(2단계 교훈 회귀 방지, record_generation_skip! 포함) | 11.3 |
| approve!은 status 유지 + approved_at 기록 | RPL-001 |
| revise_text! text_history push (iso8601(3) 문자열 비교) | RPL-011 |
| 같은 댓글 pending·posting·posted 공존 → RecordNotUnique | GEN-011 |
| rejected·hold·failed·deleted 행 뒤 pending 생성 성공(이력 보존) | GEN-011·RPL-011 |
| record_generation_skip! 기록·재기록(갱신 동작) | GEN-003 |

### test/services/instagram/client_test.rb (추가 9개)
| 테스트 | Rule ID |
|---|---|
| create_reply 성공 응답 id 문자열 반환 | 10.1.1·RPL-007 |
| comment 발송 직전 확인 GET + 기본 fields | RPL-004 |
| comment fields 지정 전달 | RPL-004 |
| 코드 368 → account_restricted | 10.1.1·RPL-010 |
| 코드 190·102 → auth | 10.1.1 |
| 코드 1·2·4·17 → temporary | 10.1.1 |
| 네트워크 오류(Errno::ECONNRESET) → temporary | 10.1.1 |
| 미분류 코드 999 → unknown | 10.1.1 |
| ReplyTargetError → target_gone, Error 외 예외 → temporary | 10.1.1 |

## 참고 사항
- 공유 스텁 부족 지점: 네트워크 오류 케이스만 테스트 파일 안에서 WebMock API(`WebMock.stub_request…to_raise`)로 직접 스텁했다. 나머지는 기존 `stub_instagram` 사용.
- GEN-011 부분 유니크 인덱스 특성 반영: 활성 상태(pending·posting·posted)는 같은 댓글에 공존할 수 없으므로 `.active`·posting/posted 차단 테스트는 댓글을 나눠 만든다.
- 기존 `create_reply` POST 본문 테스트(client_test.rb:117)는 C1이 재작성해 두었고 통과 — 추가로 성공 id 반환 테스트만 보강했다.
- 외부 API 실호출 0건(WebMock `disable_net_connect!` 하에서 전부 스텁).
