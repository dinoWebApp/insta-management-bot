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
end
