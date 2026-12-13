# 플랜 — 다시 생성 비동기화(Cloudflare 504 해소)

- 날짜: 2026-12-13 · 모드: 절약(lite) · 규모: **Standard** · 배치 이름: 다시 생성 비동기화
- 운영 실측(123d7cc 배포 후): "다시 생성" 클릭 → Cloudflare **504 Gateway time-out**(100초 초과). 원인: regenerate 액션이 **동기 HTTP 요청 안에서** Z.ai 호출(READ_TIMEOUT 120초)을 기다림 — reasoning high로 생성이 100초를 넘기며 Cloudflare 타임아웃 발생. 요청은 서버에서 계속 진행 중일 수 있으나 사용자는 오류 화면(사용자 관찰: "응답이 오래 걸려서 그런 것 같네요" — 정확한 분석).
- ARCHITECTURE_CONVENTION 정합: "시간이 걸리는 작업과 외부 API 호출은 Active Job으로".

## 수정 설계

1. **신규 잡** `app/jobs/regenerate_reply_job.rb`:
   ```ruby
   class RegenerateReplyJob < ApplicationJob
     queue_as :default
     def perform(reply_id)
       reply = InstagramReply.find_by(id: reply_id)
       return if reply.nil?
       result = ReplyGenerations::RegenerateReplyService.new.call(reply: reply)
       Rails.logger.info("[RegenerateReplyJob] reply=#{reply_id} success=#{result.success} reason=#{result.reason}")
     end
   end
   ```
   - retry_on 없음 — AI 실패는 GEN-010이 1회 재시도하고, 실패 시 실패 행으로 기록(운영자가 다시 생성·직접 작성 가능). 잡 크래시는 로그로 확인(운영자 재클릭 가능 — 멱등: 재호출 시 hold 마감 후 새 pending·GEN-011 경합 방어)
2. **컨트롤러** `comment_inboxes_controller.rb#regenerate` 재작성 — 동기 호출 제거:
   ```ruby
   def regenerate
     reply = InstagramReply.where(instagram_comment_id: params[:id]).order(:id).last
     return redirect_with_alert("다시 생성할 답글이 없습니다") unless reply
     unless ReplyGenerations::RegenerateReplyService::REGENERABLE_STATUSES.include?(reply.status)
       return redirect_with_alert("다시 생성할 수 없는 상태입니다(발송 중·발송 완료 제외)")
     end
     ReplyGenerations::RegenerateReplyJob.perform_later(reply.id)
     redirect_with_notice("다시 생성을 진행 중입니다 — 1분 내외 걸릴 수 있어요. 잠시 후 새로고침하면 새 답글이 표시됩니다")
   end
   ```
   - 활성 충돌(GEN-011) 검증은 잡의 RegenerateReplyService가 재검증(경합 방어 — 컨트롤러 1차 검사는 상태만). pending이 잡에서 mark_hold("다시 생성으로 대체") 되므로 완료 시 새 pending으로 교체
   - 기존 REGENERABLE 상태 안내 문구는 RegenerateReplyService의 failure 문구("다시 생성할 수 없는 상태입니다")와 일치시킴
3. **테스트**:
   - 신규 `test/jobs/regenerate_reply_job_test.rb` — perform이 RegenerateReplyService 호출·답글 nil 안전·성공/실패 처리(Active Job 테스트 헬퍼)
   - `test/controllers/comment_inboxes_controller_test.rb` — 기존 regenerate 동기 테스트(성공 시 새 pending 단언 등)를 **비동기 단언으로 갱신**: POST → 303 + "진행 중" 플래시 + 잡 큐잉(assert_enqueued_with RegenerateReplyJob)·재생성 불가 상태(발송 중) 리다이렉트·멘션 오염 회귀 등 기존 서비스 레벨 테스트 유지
4. **PRD** 9.3(다시 생성 행 작업 — 비동기 큐 방식·완료 표시 규약 "성공 확인 전 '발송 완료' 표시 금지"와 동일 원칙)·F6? — 9.3만(다시 생성은 생성 기능). ARCHITECTURE_CONVENTION 정합 명시

## 대상 파일·Rule ID

| 파일 | 변경 |
|:---|:---|
| `app/jobs/regenerate_reply_job.rb` | 신규 |
| `app/controllers/comment_inboxes_controller.rb` | regenerate 비동기화 |
| `test/jobs/regenerate_reply_job_test.rb` | 신규 |
| `test/controllers/comment_inboxes_controller_test.rb` | 갱신 |
| `PRD.md` 9.3 | 문서화(오케스트레이터) |

- Rule ID: RPL-011(다시 생성 계약 유지 — 서비스 무변경)·GEN-010(잡 재시도 없음 — AI 재시도는 서비스 내)·ARCHITECTURE(외부 API는 잡으로 — 본 배치 목적)

## 파이프라인·검증

- Standard: Phase 2(PRD) → Phase 3 Developer-lite → Phase 5 Reviewer-lite → 게이트 → Phase 8(브라우저 실측 생략 — 동기→비동기 구조 변경, 컨트롤러·잡 테스트로 충분, 근거 명시) → Phase 9
- 리스크: 사용자가 완료 전 새로고침하면 기존 문구가 잠시 보임(플래시로 안내·60초 부분 갱신으로 완료 표시)·잡 실패 시 hold 잔존(운영자 직접 작성/다시 생성으로 해소 가능 — 이력 남음)
