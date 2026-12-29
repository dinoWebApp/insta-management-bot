# frozen_string_literal: true

require "test_helper"

# 캡션 초안 생성 백그라운드 잡 테스트 — 게시글 생성(F10) A웨이브.
# 잡은 클라이언트를 주입받지 못하므로 WebMock으로 Z.ai 응답을 스텁한다(외부 API 실호출 금지).
# 성공 시 apply_caption!(generating→draft·caption 저장·재생성이면 history push),
# 실패 시 mark_draft!(원복 — 발행 실패가 아니다), draft 없는 id는 무해 종료.
class GeneratePostCaptionJobTest < ActiveJob::TestCase
  def setup
    @draft = PostDraft.create!(description: "소금빵 30개를 구운 모습", images_count: 3)
  end

  def stub_caption(caption)
    stub_z_ai(json: { "choices" => [ { "message" => { "content" => JSON.generate({ "caption" => caption }) },
                                      "finish_reason" => "stop" } ] })
  end

  test "성공 시 apply_caption!로 draft 상태에 caption을 저장한다" do
    @draft.mark_generating!
    stub_caption("갓 구운 소금빵이 나왔어요")

    GeneratePostCaptionJob.perform_now(@draft.id)

    @draft.reload
    assert_equal "draft", @draft.status
    assert_equal "갓 구운 소금빵이 나왔어요", @draft.caption
    assert_empty @draft.caption_history
  end

  test "기존 caption이 있는 재생성은 이전 caption을 history에 push한다" do
    @draft.update!(caption: "이전 캡션")
    @draft.mark_generating!
    stub_caption("새 캡션")

    GeneratePostCaptionJob.perform_now(@draft.id)

    @draft.reload
    assert_equal "새 캡션", @draft.caption
    assert_equal [ { "text" => "이전 캡션" } ], @draft.caption_history.map { |e| { "text" => e["text"] } }
  end

  test "생성 실패 시 mark_draft!로 generating 상태를 원복한다" do
    @draft.mark_generating!
    stub_z_ai(json: { "error" => { "code" => "1002", "message" => "인증 실패" } }, status: 401)

    GeneratePostCaptionJob.perform_now(@draft.id)

    @draft.reload
    assert_equal "draft", @draft.status # 원복 — failure_kind는 발행 실패 전용이라 건드리지 않는다
    assert_nil @draft.failure_kind
  end

  test "draft_id가 존재하지 않으면 아무 일 없이 통과한다" do
    assert_nothing_raised do
      GeneratePostCaptionJob.perform_now(999_999)
    end
    assert_equal 1, PostDraft.count # 다른 draft에 영향 없음
  end
end
