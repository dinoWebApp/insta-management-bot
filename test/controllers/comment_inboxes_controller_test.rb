# frozen_string_literal: true

require "test_helper"

# 댓글함(F8·9.3) — 목록·필터 렌더링과 행 작업 7종(RPL-001~003·011~013).
# 행 작업은 서비스에 위임하고 결과를 플래시로 표시하므로, 서비스의 외부 호출이 있는 경로는
# WebMock 가짜 응답으로 대체한다(외부 API 실호출 금지 — PRD 12.6).
class CommentInboxesControllerTest < ActionDispatch::IntegrationTest
  setup do
    Rails.cache.clear # SEC-003 시도 제한 집계 초기화 — log_in_as도 create 액션을 거친다
    @post = CollectionTestData.create_post!(permalink: "https://www.instagram.com/p/abc123/")
  end

  teardown do
    Rails.cache.clear
  end

  def make_comment(**overrides)
    CollectionTestData.create_comment!(post: @post, **overrides)
  end

  def make_reply(comment, status:, mode: "auto", **overrides)
    InstagramReply.create!({
      instagram_comment_id: comment.id, status: status, text: "답글 문구", mode: mode
    }.merge(overrides))
  end

  # --- 접근 제어(SEC-001) ---

  test "비로그인 GET /comment_inbox는 로그인 화면으로 보낸다(SEC-001)" do
    get comment_inbox_path
    assert_redirected_to login_path
  end

  test "비로그인 행 작업 POST는 로그인 화면으로 보내고 잡을 큐에 넣지 않는다(SEC-001)" do
    comment = make_comment
    assert_enqueued_jobs 0 do
      post approve_comment_inbox_path(comment)
    end
    assert_redirected_to login_path
  end

  # --- 목록·필터 렌더링 ---

  test "로그인한 목록 조회는 200으로 행·탭·필터를 렌더링하고 필터를 세션에 저장한다" do
    log_in_as
    comment = make_comment(username: "visitor1", text: "문의드립니다")
    make_reply(comment, status: "pending", mode: "approval")

    get comment_inbox_path(status: "pending_approval", q: "문의")
    assert_response :ok

    assert_select "tbody tr", count: 1
    assert_equal({ "status" => "pending_approval", "q" => "문의" }, session[:comment_inbox_filters].slice("status", "q"))
    assert_select "nav[aria-label='상태 필터'] a", 7 # 탭 7종(9.3)
  end

  test "pending 행에는 승인·수정·다시 생성·거절 작업이 나오고 확인 단계 문구가 있다(9.3·13.3)" do
    log_in_as
    comment = make_comment
    make_reply(comment, status: "pending", mode: "approval")
    get comment_inbox_path

    assert_select "form.button_to button[type=submit]", text: "승인하고 발송"
    assert_select "input[type=submit][value='거절하기']"
    assert_select "button[data-turbo-confirm]" # turbo_confirm — 확인 단계 존재
    assert_includes response.body, "이 답글을 승인해 발송하시겠습니까?"
    assert_includes response.body, "이 답글을 거절하시겠습니까?"
    assert_includes response.body, "다시 생성"
  end

  test "hold·failed·posted 행에 상태별 작업이 나온다(9.3)" do
    log_in_as
    hold_c = make_comment
    make_reply(hold_c, status: "hold", hold_reason: "사실 단정 표현")
    failed_c = make_comment
    make_reply(failed_c, status: "failed", failure_kind: "temporary", failure_message: "일시 오류")
    posted_c = make_comment
    make_reply(posted_c, status: "posted", instagram_reply_id: "ig-1", posted_at: 1.hour.ago)
    get comment_inbox_path

    assert_includes response.body, "보류 사유: 사실 단정 표현"          # 보류 사유 표시
    assert_includes response.body, "실패 사유: 일시 오류"               # 실패 사유 표시(RPL-009 근거)
    assert_includes response.body, "다시 시도"
    assert_includes response.body, "인스타그램에서 이 답글을 삭제하시겠습니까?"
  end

  test "보류·실패·거절 사유와 출처(AI·운영자)를 함께 표시하고, 상태는 색과 텍스트로 병기한다(12.5·9.3)" do
    log_in_as
    ai_reply = make_comment
    make_reply(ai_reply, status: "hold", mode: "auto", model: "glm-5.3-flash", hold_reason: "보류 사유")
    manual_c = make_comment
    make_reply(manual_c, status: "rejected", model: nil, rejected_reason: "manual_answer")
    skipped_c = make_comment(skip_reason: "validity_expired")
    get comment_inbox_path

    assert_includes response.body, "출처: AI"      # model 기록 있음 → AI 생성
    assert_includes response.body, "출처: 운영자"  # model 미기록 → 운영자 직접 작성
    assert_includes response.body, "거절 사유: 직접 답변"
    assert_includes response.body, "사유: validity_expired" # 건너뜀 사유
    assert_includes response.body, "승인 대기"              # 상태 텍스트
    assert_includes response.body, "bg-amber-50"            # 같은 상태의 색(병기)
    assert_includes response.body, "인스타그램에서 열기"     # 행 공통 열기 링크
  end

  test "모바일 카드와 데스크톱 테이블이 함께 렌더되고 카드에 pending 행 작업 폼이 있다(9.3 반응형)" do
    log_in_as
    comment = make_comment(username: "visitor2", text: "질문 있습니다")
    make_reply(comment, status: "pending", mode: "approval")
    get comment_inbox_path

    assert_response :ok
    assert_select "[data-inbox-card]", count: 1  # 모바일 카드 — 행당 1개
    assert_select "table"                        # 데스크톱 테이블(DOM에는 항상 존재 — md:는 CSS)
    assert_select "[data-inbox-card] form.button_to button[type=submit]", text: "승인하고 발송"
    assert_select "[data-inbox-card] form[action='#{revise_comment_inbox_path(comment)}']"
  end

  test "조건에 맞는 댓글이 없으면 안내 문구를 보여준다" do
    log_in_as
    get comment_inbox_path(status: "posted")
    assert_response :ok
    assert_includes response.body, "조건에 맞는 댓글이 없습니다"
  end

  # --- 승인(RPL-001) ---

  test "승인은 approval 모드 pending 답글을 ApproveReplyService에 위임하고 발송 잡을 큐잉한다(RPL-001)" do
    log_in_as
    comment = make_comment
    reply = make_reply(comment, status: "pending", mode: "approval")

    assert_enqueued_with(job: SendRepliesJob) do
      post approve_comment_inbox_path(comment)
    end
    assert_response :see_other
    assert_equal "승인했습니다 — 발송이 곧 진행됩니다", flash[:notice]
    reply.reload
    assert_not_nil reply.approved_at # 승인 기록 — 상태는 발송 잡이 posting으로 넘긴다
  end

  test "auto 모드 답글은 승인하지 못하고 alert 플래시를 돌려준다(RPL-001·RPL-002)" do
    log_in_as
    comment = make_comment
    make_reply(comment, status: "pending", mode: "auto")

    assert_no_enqueued_jobs do
      post approve_comment_inbox_path(comment)
    end
    assert_equal "승인 모드로 생성된 답글만 승인할 수 있습니다", flash[:alert]
  end

  test "승인 대기 답글이 없으면 alert로 돌려온다" do
    log_in_as
    comment = make_comment
    post approve_comment_inbox_path(comment)
    assert_equal "승인 대기 답글이 없습니다", flash[:alert]
  end

  # --- 일괄 승인 발송(RPL-001 — 현재 필터 조건 목록만, 2026-12-16 운영 실측) ---

  test "일괄 승인은 현재 필터의 승인 대기 답글을 승인하고 발송 잡을 큐잉한다(RPL-001)" do
    log_in_as
    c1 = make_comment
    c2 = make_comment
    r1 = make_reply(c1, status: "pending", mode: "approval")
    r2 = make_reply(c2, status: "pending", mode: "approval")

    assert_enqueued_jobs 3, only: SendRepliesJob do # 승인 서비스 건당 1회 + 컨트롤러 마감 1회(dashboards#approve_all과 동일 패턴)
      post approve_all_comment_inbox_path
    end
    assert_response :see_other
    assert_equal "승인 대기 2건을 승인했습니다 — 발송이 곧 진행됩니다", flash[:notice]
    assert_not_nil r1.reload.approved_at
    assert_not_nil r2.reload.approved_at
  end

  test "일괄 승인은 요청 필터(게시글)를 적용해 해당 목록만 승인한다(RPL-001·9.3)" do
    # button_to가 현재 필터를 query params로 전달 — 컨트롤러가 filter_params로 받아 서비스에 넘긴다
    log_in_as
    post_a = CollectionTestData.create_post!
    post_b = CollectionTestData.create_post!
    reply_a = make_reply(make_comment(post: post_a), status: "pending", mode: "approval")
    reply_b = make_reply(make_comment(post: post_b), status: "pending", mode: "approval")

    post approve_all_comment_inbox_path, params: { instagram_post_id: post_a.id }

    assert_equal "승인 대기 1건을 승인했습니다 — 발송이 곧 진행됩니다", flash[:notice]
    assert_not_nil reply_a.reload.approved_at
    assert_nil reply_b.reload.approved_at # 필터 밖 게시글의 답글은 그대로
  end

  test "승인 대상이 없으면 alert로 돌려오고 발송 잡을 큐잉하지 않는다(RPL-001)" do
    log_in_as
    assert_no_enqueued_jobs do
      post approve_all_comment_inbox_path
    end
    assert_equal "승인할 답글이 없습니다", flash[:alert]
  end

  test "일괄 승인 뒤에는 저장된 필터로 목록으로 돌려보낸다(세션 필터 유지)" do
    log_in_as
    make_reply(make_comment, status: "pending", mode: "approval")
    get comment_inbox_path(status: "pending_approval", q: "문의") # 필터 저장

    post approve_all_comment_inbox_path
    assert_redirected_to comment_inbox_path(status: "pending_approval", q: "문의")
  end

  # --- 문구 수정·거절(RPL-011) ---

  test "수정은 새 문구를 저장하고 직전 문구를 이력으로 남긴다(RPL-011)" do
    log_in_as
    comment = make_comment
    reply = make_reply(comment, status: "pending", mode: "approval")

    post revise_comment_inbox_path(comment), params: { text: "수정된 문구입니다" }
    assert_response :see_other
    assert_equal "답글 문구를 수정했습니다", flash[:notice]
    reply.reload
    assert_equal "수정된 문구입니다", reply.text
    assert_equal 1, Array(reply.text_history).size # 직전 문구 이력(RPL-011)
  end

  test "URL이 포함된 문구로는 수정할 수 없다(GEN-006)" do
    log_in_as
    comment = make_comment
    reply = make_reply(comment, status: "pending", mode: "approval")

    post revise_comment_inbox_path(comment), params: { text: "자세한 것은 https://example.com 에서" }
    assert_equal "URL이 포함된 문구로는 수정할 수 없습니다", flash[:alert]
    reply.reload
    assert_equal "답글 문구", reply.text # 변경되지 않는다
  end

  test "보류 행도 문구를 수정할 수 있다(운영자 직접 수정 확대 — RPL-011)" do
    log_in_as
    comment = make_comment
    reply = make_reply(comment, status: "hold", mode: "approval")

    post revise_comment_inbox_path(comment), params: { text: "보류 행을 고친 문구" }
    assert_response :see_other
    assert_equal "답글 문구를 수정했습니다", flash[:notice]
    reply.reload
    assert_equal "보류 행을 고친 문구", reply.text
    assert_equal "hold", reply.status # 수정은 상태를 바꾸지 않는다
    assert_equal 1, Array(reply.text_history).size
  end

  test "posting·posted 행은 수정할 수 없다(이미 발송 흐름에 있거나 공개됐다 — RPL-011)" do
    log_in_as
    comment = make_comment
    reply = make_reply(comment, status: "posted", mode: "approval")

    post revise_comment_inbox_path(comment), params: { text: "고친 문구" }
    assert_equal "수정할 답글이 없습니다", flash[:alert]
    reply.reload
    assert_equal "답글 문구", reply.text
  end

  test "거절은 사유를 기록하고 행은 이력으로 남는다(RPL-011)" do
    log_in_as
    comment = make_comment
    reply = make_reply(comment, status: "pending", mode: "approval")

    post reject_comment_inbox_path(comment), params: { reason: "manual_answer" }
    assert_response :see_other
    assert_equal "답글을 거절했습니다", flash[:notice]
    reply.reload
    assert_equal "rejected", reply.status
    assert_equal "manual_answer", reply.rejected_reason
  end

  test "알 수 없는 거절 사유는 거절하지 못한다" do
    log_in_as
    comment = make_comment
    make_reply(comment, status: "pending", mode: "approval")

    post reject_comment_inbox_path(comment), params: { reason: "why_not" }
    assert_equal "알 수 없는 거절 사유입니다", flash[:alert]
  end

  # --- 직접 작성(RPL-012·GEN-011) ---

  test "직접 작성은 운영자 문구로 답글을 만들어 발송 대기열에 넣는다(RPL-012)" do
    log_in_as
    comment = make_comment

    assert_enqueued_with(job: SendRepliesJob) do
      post manual_comment_inbox_path(comment), params: { text: "직접 확인하고 답변드립니다" }
    end
    assert_equal "직접 작성한 답글을 발송 대기열에 넣었습니다", flash[:notice]
    reply = InstagramReply.find_by(instagram_comment_id: comment.id)
    assert_equal "pending", reply.status
    assert_equal "직접 확인하고 답변드립니다", reply.text
    assert_not_nil reply.approved_at # 운영자 작성 자체가 승인
    assert_nil reply.model           # 출처 표시 — 운영자
  end

  test "활성 답글이 있는 댓글에는 직접 작성으로 새 답글을 만들지 못한다(GEN-011)" do
    log_in_as
    comment = make_comment
    make_reply(comment, status: "pending", mode: "approval")

    assert_no_enqueued_jobs do
      post manual_comment_inbox_path(comment), params: { text: "또 답변" }
    end
    assert_equal "이 답글은 이미 발송 흐름에 있습니다", flash[:alert]
    assert_equal 1, InstagramReply.where(instagram_comment_id: comment.id).count
  end

  # --- 다시 생성(RPL-011·GEN-011) ---

  # 다시 생성은 백그라운드 잡(PRD 9.3) — reasoning high 생성이 100초를 넘기면 Cloudflare 504가
  # 나므로 컨트롤러는 잡을 큐잉만 하고 즉시 "진행 중" 안내로 응답한다(2026-12-13 운영 장애).
  test "다시 생성은 RegenerateReplyJob을 큐잉하고 진행 중 안내로 응답한다(RPL-011)" do
    log_in_as
    comment = make_comment(collected_with_bot_on: true)
    reply = make_reply(comment, status: "hold", hold_reason: "가드: 사실 단정")

    assert_enqueued_with job: RegenerateReplyJob, args: [ reply.id ] do
      post regenerate_comment_inbox_path(comment)
    end

    assert_response :see_other
    assert_match(/진행 중/, flash[:notice])
    # 잡이 큐잉만 하므로 요청 안에서 새 답글이 만들어지지 않는다
    assert_equal 1, InstagramReply.where(instagram_comment_id: comment.id).count
  end

  test "발송 중·발송 완료 답글은 다시 생성을 즉시 거절하고 잡을 큐잉하지 않는다(RPL-011)" do
    log_in_as
    comment = make_comment
    make_reply(comment, status: "posted", instagram_reply_id: "ig-1", posted_at: 1.hour.ago)

    assert_no_enqueued_jobs do
      post regenerate_comment_inbox_path(comment)
    end
    assert_equal "발송 중이거나 발송된 답글은 다시 생성할 수 없습니다", flash[:alert]
    assert_equal 1, InstagramReply.where(instagram_comment_id: comment.id).count
  end

  test "답글이 아예 없으면 다시 생성하지 못하고 alert로 돌려온다" do
    log_in_as
    comment = make_comment
    post regenerate_comment_inbox_path(comment)
    assert_equal "다시 생성할 답글이 없습니다", flash[:alert]
  end

  # --- 발송 완료 답글 삭제(RPL-013) ---

  test "발송 완료 답글 삭제는 Instagram API를 호출하고 deleted로 마감한다(RPL-013)" do
    log_in_as
    create_connection!
    comment = make_comment
    reply = make_reply(comment, status: "posted", instagram_reply_id: "ig-reply-77", posted_at: 1.hour.ago)
    WebMock.stub_request(:delete, %r{\Ahttps://graph\.facebook\.com/}).to_return(
      status: 200, body: JSON.generate({ "success" => true })
    )

    post delete_posted_comment_inbox_path(comment)
    assert_response :see_other
    assert_equal "인스타그램에서 답글을 삭제했습니다", flash[:notice]
    reply.reload
    assert_equal "deleted", reply.status # RPL-013 — deleted 마감
  end

  test "발송 완료 답글이 없으면 삭제하지 않고 alert로 돌려온다(RPL-013)" do
    log_in_as
    comment = make_comment
    make_reply(comment, status: "pending", mode: "approval")
    post delete_posted_comment_inbox_path(comment)
    assert_equal "발송 완료된 답글이 없습니다", flash[:alert]
    assert_equal "pending", InstagramReply.find_by(instagram_comment_id: comment.id).status
  end

  # --- 발송 재시도(RPL-009) ---

  test "발송 재시도는 실패 행과 무관하게 잡 1건을 큐잉한다(RPL-009 — 상한·간격은 잡이 관리)" do
    log_in_as
    comment = make_comment
    make_reply(comment, status: "failed", failure_kind: "temporary", failure_message: "일시 오류")

    assert_enqueued_with(job: SendRepliesJob) do
      post retry_send_comment_inbox_path(comment)
    end
    assert_equal "발송 재시도를 큐에 넣었습니다", flash[:notice]
  end

  # --- 예외 경로 ---

  test "존재하지 않는 댓글 id의 행 작업은 alert로 돌려온다(RecordNotFound)" do
    log_in_as
    post manual_comment_inbox_path(id: 999_999), params: { text: "답변" }
    assert_response :see_other
    assert_equal "댓글을 찾을 수 없습니다", flash[:alert]
  end

  test "행 작업 뒤에는 저장된 필터로 목록으로 돌려보낸다" do
    log_in_as
    comment = make_comment
    make_reply(comment, status: "pending", mode: "approval")
    get comment_inbox_path(status: "pending_approval", q: "문의") # 필터 저장

    post approve_comment_inbox_path(comment)
    assert_redirected_to comment_inbox_path(status: "pending_approval", q: "문의")
  end
end
