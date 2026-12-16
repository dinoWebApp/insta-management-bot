# frozen_string_literal: true

require "test_helper"

# Batch C 기반 계약 테스트 — InstagramReply 저장 구조·상태 전이(PRD 11.3·8.4).
class InstagramReplyTest < ActiveSupport::TestCase
  setup do
    @post = CollectionTestData.create_post!
    @comment = CollectionTestData.create_comment!(post: @post)
  end

  def create_reply(**overrides)
    overrides[:instagram_comment] = overrides.delete(:comment) if overrides.key?(:comment)
    InstagramReply.create!({
      instagram_comment: @comment,
      text: "감사합니다",
      mode: "auto"
    }.merge(overrides))
  end

  # === 상수·기본값 (11.3) ===

  test "STATUS·FAILURE_KINDS·MODES 상수는 11.3 계약과 일치한다" do
    assert_equal %w[pending posting posted failed hold rejected deleted], InstagramReply::STATUS
    assert_equal %w[target_gone account_restricted auth temporary unknown], InstagramReply::FAILURE_KINDS
    assert_equal %w[auto approval], InstagramReply::MODES
  end

  test "생성 시 status 기본값은 pending이고 generation_count는 1이다 (11.3)" do
    reply = create_reply
    assert_equal "pending", reply.status
    assert_equal 1, reply.generation_count
    assert_nil reply.failure_kind
    assert_equal [], reply.text_history
  end

  test "text·mode는 필수이고 status는 STATUS 밖 값을 거절한다 (11.3)" do
    assert_raises(ActiveRecord::RecordInvalid) { create_reply(text: nil) }
    assert_raises(ActiveRecord::RecordInvalid) { create_reply(mode: "manual") }
    assert_raises(ActiveRecord::RecordInvalid) { create_reply(status: "sent") }
  end

  test "failure_kind는 FAILURE_KINDS 밖 값을 거절한다 (11.3)" do
    assert_raises(ActiveRecord::RecordInvalid) { create_reply(failure_kind: "boom") }
  end

  # === .active 스코프 (GEN-011) ===

  test ".active는 pending·posting·posted만 반환한다 (GEN-011)" do
    # 활성 상태는 같은 댓글에 공존할 수 없으므로(GEN-011 유니크) 댓글을 나눠 만든다.
    pending = create_reply
    posting = create_reply(comment: CollectionTestData.create_comment!(post: @post), status: "posting")
    posted = create_reply(comment: CollectionTestData.create_comment!(post: @post),
                          status: "posted", instagram_reply_id: "r1")
    inactive = create_reply(comment: CollectionTestData.create_comment!(post: @post), status: "failed",
                            failure_kind: "temporary")
    create_reply(comment: CollectionTestData.create_comment!(post: @post), status: "hold")
    create_reply(comment: CollectionTestData.create_comment!(post: @post), status: "rejected")
    create_reply(comment: CollectionTestData.create_comment!(post: @post), status: "deleted")

    assert_equal(
      [ pending.id, posting.id, posted.id ].sort,
      InstagramReply.active.order(:id).pluck(:id)
    )
    assert_not InstagramReply.active.exists?(inactive.id)
  end

  # === 상태 전이 (PRD 8.4) — 키워드 전용 인자 회귀 방지 ===

  test "mark_posting!은 pending을 posting으로 바꾸고 at: 키워드 시각을 updated_at에 기록한다 (8.4·RPL-007)" do
    reply = create_reply
    at = Time.zone.local(2026, 12, 12, 10, 0, 0)

    reply.mark_posting!(at: at)

    assert_equal "posting", reply.status
    assert_equal at, reply.updated_at
  end

  test "mark_posted!은 성공 응답의 답글 id·posted_at을 기록한다 — posting 전 없어도 된다 (RPL-007·11.3)" do
    reply = create_reply
    assert_nil reply.instagram_reply_id
    posted_at = Time.zone.local(2026, 12, 12, 10, 0, 5)

    reply.mark_posted!(instagram_reply_id: "ig-reply-1", posted_at: posted_at)

    assert_equal "posted", reply.status
    assert_equal "ig-reply-1", reply.instagram_reply_id
    assert_equal posted_at, reply.posted_at
  end

  test "mark_failed!은 실패 분류·메시지를 기록하고 뒤 mark_posting!으로 재복귀한다 (10.1.1·11.3)" do
    reply = create_reply
    at = Time.zone.local(2026, 12, 12, 10, 1, 0)

    reply.mark_failed!(kind: "temporary", message: "일시 오류", at: at)

    assert_equal "failed", reply.status
    assert_equal "temporary", reply.failure_kind
    assert_equal "일시 오류", reply.failure_message

    reply.mark_posting!
    assert_equal "posting", reply.status
    assert_equal "temporary", reply.failure_kind # 분류는 이력으로 남는다
  end

  test "mark_failed!은 FAILURE_KINDS 밖 분류를 ArgumentError로 거절한다 (11.3)" do
    reply = create_reply

    error = assert_raises(ArgumentError) { reply.mark_failed!(kind: "boom") }
    assert_match(/알 수 없는 실패 분류/, error.message)
    assert_equal "pending", reply.reload.status
  end

  test "mark_hold!·mark_rejected!은 사유를 기록하고 상태를 바꾼다 (GEN-004·RPL-011)" do
    at = Time.zone.local(2026, 12, 12, 10, 2, 0)

    hold = create_reply
    hold.mark_hold!(reason: "확실하지 않은 질문", at: at)
    assert_equal "hold", hold.status
    assert_equal "확실하지 않은 질문", hold.hold_reason

    rejected = create_reply(text: "다시 쓴 문구")
    rejected.mark_rejected!(reason: "운영자가 거절", at: at)
    assert_equal "rejected", rejected.status
    assert_equal "운영자가 거절", rejected.rejected_reason
  end

  test "mark_deleted!은 posted 답글을 deleted로 바꾼다 (RPL-013)" do
    reply = create_reply
    reply.mark_posted!(instagram_reply_id: "r1")

    reply.mark_deleted!

    assert_equal "deleted", reply.status
  end

  # === 키워드 전용 인자 회귀 (2단계 교훈 — 위치 인자 호출은 ArgumentError여야 한다) ===

  test "전이 메서드의 at·posted_at은 키워드 전용이다 — 위치 인자는 ArgumentError (11.3)" do
    reply = create_reply

    assert_raises(ArgumentError) { reply.mark_posting!(Time.current) }
    assert_raises(ArgumentError) { reply.mark_posted!("r1", Time.current) }
    assert_raises(ArgumentError) { reply.mark_failed!("temporary") }
    assert_raises(ArgumentError) { reply.mark_hold!("사유", Time.current) }
    assert_raises(ArgumentError) { reply.mark_rejected!("사유", Time.current) }
    assert_raises(ArgumentError) { reply.approve!(Time.current) }
    assert_raises(ArgumentError) { @comment.record_generation_skip!("사유", Time.current) }
  end

  # === 승인·수정 (RPL-001·RPL-011) ===

  test "approve!은 status를 유지한 채 approved_at만 기록한다 (RPL-001)" do
    reply = create_reply
    at = Time.zone.local(2026, 12, 12, 11, 0, 0)

    reply.approve!(at: at)

    assert_equal "pending", reply.status
    assert_equal at, reply.approved_at
  end

  test "send_waiting?은 승인된 pending에서 true, 미승인과 posted에서 false (9.3)" do
    reply = create_reply

    refute reply.send_waiting? # 미승인

    reply.approve!
    assert reply.send_waiting? # 승인됨·발송 대기

    reply.mark_posted!(instagram_reply_id: reply.id, posted_at: Time.current)
    refute reply.send_waiting? # 발송 완료
  end

  test "send_waiting?은 posting에서 false (9.3)" do
    reply = create_reply
    reply.approve!

    reply.update!(status: "posting")

    refute reply.send_waiting? # 발송 진행 중은 대기가 아니다
  end

  test "revise_text!은 직전 문구를 text_history에 push하고 text를 갱신한다 (RPL-011)" do
    reply = create_reply(text: "첫 문구")
    at = Time.zone.local(2026, 12, 12, 12, 0, 0)

    reply.revise_text!("수정 문구", at: at)

    assert_equal "수정 문구", reply.text
    assert_equal [ { "text" => "첫 문구", "at" => at.iso8601(3) } ], reply.text_history

    # M6 — 두 번째 수정도 at: 고정. 내부 Time.current와 단언 시점 사이의 1ms 경계 경합
    # (전체 스위트 간헐 실패)을 제거하고 "이력에 수정 시각이 기록된다"는 단언 의미는 유지한다.
    at2 = Time.zone.local(2026, 12, 12, 12, 30, 0)
    reply.revise_text!("두 번째 수정", at: at2)
    assert_equal(
      [ { "text" => "첫 문구", "at" => at.iso8601(3) }, { "text" => "수정 문구", "at" => at2.iso8601(3) } ],
      reply.text_history
    )
  end

  # === GEN-011 부분 유니크 인덱스 ===

  test "같은 댓글에 활성 답글(pending)이 있으면 새 pending 생성은 RecordNotUnique다 (GEN-011)" do
    create_reply

    error = assert_raises(ActiveRecord::RecordNotUnique) { create_reply }
    assert_match(/UNIQUE/, error.message.to_s)
  end

  test "같은 댓글에 posting·posted 행이 있어도 활성 생성은 차단된다 (GEN-011)" do
    create_reply(status: "posting")
    assert_raises(ActiveRecord::RecordNotUnique) { create_reply }

    posted_comment = CollectionTestData.create_comment!(post: @post)
    create_reply(comment: posted_comment, status: "posted", instagram_reply_id: "r2")
    assert_raises(ActiveRecord::RecordNotUnique) { create_reply(comment: posted_comment) }
  end

  test "거절·보류·실패·삭제 행이 있으면 새 pending 생성이 성공한다 — 이력 보존 (GEN-011·RPL-011)" do
    create_reply(status: "rejected", rejected_reason: "거절")
    create_reply(status: "hold", hold_reason: "보류")
    create_reply(status: "failed", failure_kind: "auth")
    create_reply(status: "deleted")

    assert create_reply, "비활성 행 4개 뒤에도 pending 생성이 가능해야 한다"
    assert_equal 5, InstagramReply.where(instagram_comment_id: @comment.id).count
  end

  # === InstagramComment#record_generation_skip! (GEN-003, PRD 11.3) ===

  test "record_generation_skip!은 제외 사유와 시각을 기록한다 (GEN-003)" do
    at = Time.zone.local(2026, 12, 12, 9, 0, 0)

    @comment.record_generation_skip!("유효 시간 경과", at: at)

    assert_equal "유효 시간 경과", @comment.skip_reason
    assert_equal at, @comment.skip_at
  end

  test "record_generation_skip!은 재호출하면 사유를 갱신해 기록한다 (GEN-003)" do
    @comment.record_generation_skip!("봇 꺼진 동안의 댓글", at: Time.zone.local(2026, 12, 12, 9, 0, 0))
    @comment.record_generation_skip!("사유 변경", at: Time.zone.local(2026, 12, 12, 9, 5, 0))

    assert_equal "사유 변경", @comment.skip_reason
    assert_equal Time.zone.local(2026, 12, 12, 9, 5, 0), @comment.skip_at
  end
end
