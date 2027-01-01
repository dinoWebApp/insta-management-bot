# frozen_string_literal: true

require "test_helper"

# 게시글 생성(F10) 초안 모델 — 상태 전이·이미지 헬퍼·토큰 규약(PUB-001~005).
class PostDraftTest < ActiveSupport::TestCase
  def draft(**attrs)
    PostDraft.create!(description: "고기파티 사진 설명", **attrs)
  end

  def build(**attrs)
    PostDraft.new(description: "고기파티 사진 설명", **attrs)
  end

  test "새 초안은 status=draft·images_count=0이고 image_token이 자동 생성된다(32hex)" do
    d = draft

    assert_equal "draft", d.status
    assert_equal 0, d.images_count
    assert_match(/\A[0-9a-f]{32}\z/, d.image_token)
  end

  test "description이 없으면 저장되지 않는다" do
    d = PostDraft.new(description: "")

    assert_not d.valid?
    assert_not_nil d.errors[:description]
  end

  test "images_count는 0~10 범위만 허용된다(PUB-005)" do
    assert_not build(images_count: -1).valid?
    assert build(images_count: 0).valid?
    assert build(images_count: 10).valid?
    assert_not build(images_count: 11).valid?
  end

  test "status는 정의된 6종만 허용된다" do
    assert_not build(status: "bogus").valid?
  end

  test "mark_generating!은 draft→generating으로 전환한다" do
    d = draft
    d.mark_generating!

    assert_equal "generating", d.status
  end

  test "mark_generating!은 draft가 아니면 전환을 거부한다" do
    d = draft(status: "approved")

    error = assert_raises(PostDraft::InvalidTransition) { d.mark_generating! }

    assert_equal "approved", d.reload.status
    assert_includes error.message, "draft"
  end

  test "apply_caption!은 generating→draft로 돌아오고 caption을 저장한다" do
    d = draft
    d.mark_generating!

    d.apply_caption!("오늘 고기파티 초안입니다")

    assert_equal "draft", d.status
    assert_equal "오늘 고기파티 초안입니다", d.caption
    assert_empty d.caption_history
  end

  test "apply_caption!은 기존 caption을 caption_history에 남긴다" do
    d = draft
    d.mark_generating!
    d.apply_caption!("첫 초안")
    d.mark_generating!
    d.apply_caption!("다시 만든 초안")

    assert_equal "다시 만든 초안", d.caption
    assert_equal 1, d.caption_history.size
    assert_equal "첫 초안", d.caption_history.first["text"]
    assert_not_nil d.caption_history.first["at"]
  end

  test "mark_draft!은 generating→draft로 되돌린다 — 캡션 생성 실패 원복" do
    d = draft
    d.mark_generating!

    d.mark_draft!

    assert_equal "draft", d.status
  end

  test "mark_draft!은 generating이 아니면 거부한다" do
    d = draft

    assert_raises(PostDraft::InvalidTransition) { d.mark_draft! }

    assert_equal "draft", d.reload.status
  end

  test "apply_caption!은 generating이 아니면 거부한다" do
    d = draft(status: "approved")

    assert_raises(PostDraft::InvalidTransition) { d.apply_caption!("무시") }

    assert_nil d.caption
  end

  test "approve!은 draft→approved로 전환한다(PUB-001)" do
    d = draft
    d.approve!

    assert_equal "approved", d.status
  end

  test "approve!은 draft가 아니면 거부한다" do
    d = draft(status: "published")

    assert_raises(PostDraft::InvalidTransition) { d.approve! }
  end

  test "mark_publishing!은 approved→publishing으로 전환한다" do
    d = draft
    d.approve!
    d.mark_publishing!

    assert_equal "publishing", d.status
  end

  test "mark_publishing!은 approved가 아니면 거부한다 — 미승인 발행 차단(PUB-001)" do
    d = draft

    assert_raises(PostDraft::InvalidTransition) { d.mark_publishing! }

    assert_equal "draft", d.reload.status
  end

  test "mark_published!은 publishing→published로 전환하고 published_at을 기록한다(PUB-002)" do
    d = draft
    d.approve!
    d.mark_publishing!
    d.mark_published!

    assert_equal "published", d.status
    assert_not_nil d.published_at
  end

  test "mark_published!은 publishing이 아니면 거부한다 — 성공 응답 없이 완료 표시 금지(PUB-002)" do
    d = draft(status: "approved")

    assert_raises(PostDraft::InvalidTransition) { d.mark_published! }

    assert_nil d.reload.published_at
  end

  test "fail!(temporary)은 publishing에서 approved로 복귀하고 사유를 남긴다 — 재발행 가능(PUB-004)" do
    d = draft
    d.approve!
    d.mark_publishing!

    d.fail!("temporary", "타임아웃")

    assert_equal "approved", d.status
    assert_equal "temporary", d.failure_kind
    assert_equal "타임아웃", d.failure_message
    assert d.retryable_failure?
  end

  test "fail!(permission·rate_limit)은 failed로 고정하고 재시도 불가다(PUB-004)" do
    { "permission" => "권한 없음", "rate_limit" => "한도 초과" }.each do |kind, msg|
      d = draft
      d.approve!
      d.mark_publishing!

      d.fail!(kind, msg)

      assert_equal "failed", d.status
      assert_not d.retryable_failure?
    end
  end

  test "fail!은 publishing이 아니면 상태를 바꾸지 않고 사유만 남긴다" do
    d = draft(status: "approved")

    d.fail!("temporary", "잡 중단")

    assert_equal "approved", d.status
    assert_equal "temporary", d.failure_kind
  end

  test "fail!은 알 수 없는 사유를 거부한다" do
    d = draft

    assert_raises(ArgumentError) { d.fail!("unknown", "?") }
  end

  test "image_path_on_disk는 storage/uploads/<token>/<n>.jpg 경로를 만든다" do
    d = draft

    expected = Rails.root.join("storage/uploads", d.image_token, "3.jpg").to_s
    assert_equal expected, d.image_path_on_disk(3)
  end

  test "image_url은 public_base_url과 결합한 공개 URL을 만든다" do
    d = draft

    assert_equal "http://localhost:3000/uploads/#{d.image_token}/1", d.image_url(1)
  end

  test "images_full?은 10장에서 true다(PUB-005)" do
    assert_not draft.images_full?
    assert draft(images_count: 10).images_full?
  end

  test "cleanup_images!은 이미지 디렉터리를 지운다" do
    d = draft
    dir = Rails.root.join("storage/uploads", d.image_token)
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, "1.jpg"), "x")

    d.cleanup_images!

    assert_not File.exist?(dir)
  ensure
    FileUtils.rm_rf(dir)
  end

  # === 발행 중단 복구(M1 — fail_stale_publishing!) ===

  test "fail_stale_publishing!은 10분 지난 publishing을 approved로 복귀시키고 사유를 남긴다" do
    d = draft(status: "publishing")
    d.update_columns(updated_at: 11.minutes.ago)

    PostDraft.fail_stale_publishing!

    d.reload
    assert_equal "approved", d.status # temporary — [다시 발행] 가능
    assert_equal "temporary", d.failure_kind
    assert_equal "발행이 중단되었습니다 — 다시 발행해 주세요", d.failure_message
  end

  test "fail_stale_publishing!은 10분 이내 publishing은 그대로 둔다(진행 중 발행 보호)" do
    d = draft(status: "publishing")

    PostDraft.fail_stale_publishing!

    assert_equal "publishing", d.reload.status
    assert_nil d.failure_kind
  end

  # === 예약 발행(PUB-007) ===

  test "schedule!은 approved→scheduled로 전환하고 scheduled_at을 저장한다" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0) do
      d = draft
      d.approve!

      at = Time.zone.local(2027, 1, 2, 18, 30, 0)
      d.schedule!(at)

      assert_equal "scheduled", d.reload.status
      assert_equal at, d.scheduled_at
      assert_not d.publish_due? # 미래 예약 — 아직 발행 대상 아님
    end
  end

  test "schedule!은 과거·현재 시각을 거절하고 상태를 유지한다(PUB-007)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0) do
      d = draft
      d.approve!

      error = assert_raises(PostDraft::InvalidTransition) { d.schedule!(1.minute.ago) }
      assert_includes error.message, "미래"

      assert_raises(PostDraft::InvalidTransition) { d.schedule!(Time.current) }
      assert_equal "approved", d.reload.status
      assert_nil d.scheduled_at
    end
  end

  test "schedule!은 draft·publishing 등 다른 상태에서 거부한다" do
    d = draft # draft 상태

    error = assert_raises(PostDraft::InvalidTransition) { d.schedule!(1.hour.from_now) }

    assert_includes error.message, "승인"
    assert_equal "draft", d.reload.status
  end

  test "scheduled 상태에서 schedule!을 다시 부르면 예약 시각을 갱신한다(예약 변경)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0) do
      d = draft
      d.approve!
      d.schedule!(Time.zone.local(2027, 1, 2, 18, 0, 0))

      new_at = Time.zone.local(2027, 1, 3, 12, 0, 0)
      d.schedule!(new_at)

      assert_equal "scheduled", d.reload.status
      assert_equal new_at, d.scheduled_at
    end
  end

  test "publish_due?는 예약 시각이 지나면 true다(경계 — 1분 후 due)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0)
    d = draft
    d.approve!
    d.schedule!(1.minute.from_now)

    travel 1.minute
    assert d.reload.publish_due?
  ensure
    travel_back
  end

  test "cancel_schedule!은 scheduled→approved로 복귀하고 scheduled_at을 비운다" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0) do
      d = draft
      d.approve!
      d.schedule!(1.day.from_now)

      d.cancel_schedule!

      assert_equal "approved", d.reload.status
      assert_nil d.scheduled_at
    end
  end

  test "fail!(temporary)은 scheduled를 예약 해제해 approved+scheduled_at nil로 복귀시킨다(CRITICAL-1 — 재큐잉 루프 방지)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0)
    d = draft(images_count: 0)
    d.approve!
    d.schedule!(1.minute.from_now)

    d.fail!("temporary", "사진이 1장 이상 필요합니다")

    assert_equal "approved", d.reload.status
    assert_nil d.scheduled_at
    assert_equal "temporary", d.failure_kind
  ensure
    travel_back
  end

  test "fail!(permission·rate_limit)은 scheduled를 failed로 고정한다(PUB-004)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0)
    d = draft
    d.approve!
    d.schedule!(1.minute.from_now)

    d.fail!("permission", "인스타 발행 권한이 없습니다")

    assert_equal "failed", d.reload.status
  ensure
    travel_back
  end

  test "scheduled 상태도 mark_publishing!으로 발행을 시작할 수 있다(예약 발행 체인)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0)
    d = draft
    d.approve!
    d.schedule!(1.minute.from_now)

    travel 1.minute
    d.reload.mark_publishing!
    assert_equal "publishing", d.status
  ensure
    travel_back
  end
end
