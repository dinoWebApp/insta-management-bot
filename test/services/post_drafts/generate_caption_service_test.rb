# frozen_string_literal: true

require "test_helper"

# 캡션 초안 생성 서비스 테스트 — 게시글 생성(F10) A웨이브.
# Z.ai 응답은 WebMock 스텁으로만 대체한다(외부 API 실호출 금지 — PRD 12.6).
# 재시도 상한 1회(GEN-010 준용), 실패 사유는 한글 메시지(SEC-004 — 토큰·키·본문 미포함),
# 서비스는 draft 상태를 건드리지 않는다(원복은 잡 몫).
class PostDrafts::GenerateCaptionServiceTest < ActiveSupport::TestCase
  include CollectionTestData

  def setup
    @draft = PostDraft.create!(description: "소금빵 30개를 구운 모습", images_count: 3)
    @captured_bodies = []
  end

  def service
    PostDrafts::GenerateCaptionService.new(draft: @draft)
  end

  # Z.ai 스텁 — 요청 본문을 기록하고 순차 응답(JSON 문자열 배열)을 돌려준다.
  # WebMock은 마지막 스텁이 우선하므로 응답이 2개 필요한 재시도 경로는 to_return 체인으로 순서 보장.
  def stub_z_ai_capturing(*contents)
    stub = WebMock.stub_request(:post, ExternalApiStubs::Z_AI_ENDPOINT).with do |request|
      @captured_bodies << request.body
      true
    end
    contents.each do |content|
      stub = stub.to_return(
        status: 200,
        body: JSON.generate({ "choices" => [ { "message" => { "content" => content },
                                "finish_reason" => "stop" } ] }),
        headers: { "Content-Type" => "application/json" }
      )
    end
    stub
  end

  def caption_content(caption)
    JSON.generate({ "caption" => caption })
  end

  def request_bodies_last
    @captured_bodies.last.to_s
  end

  test "사진 설명과 최근 캡션 예시를 프롬프트에 담아 정상 생성한다" do
    InstagramPost.create!(instagram_account_id: account_id,
                          instagram_media_id: "media-a-#{SecureRandom.hex(4)}", media_type: "IMAGE",
                          media_product_type: "FEED", caption: "오늘 구운 소금빵 🥐 #소금빵",
                          posted_at: Time.current - 2.days)
    InstagramPost.create!(instagram_account_id: account_id,
                          instagram_media_id: "media-b-#{SecureRandom.hex(4)}", media_type: "IMAGE",
                          media_product_type: "FEED", caption: "  ", # blank 제외
                          posted_at: Time.current - 1.day)
    stub_z_ai_capturing(caption_content("갓 구운 소금빵이 나왔어요 🥐 #소금빵"))

    result = service.call

    assert_includes request_bodies_last, "소금빵 30개를 구운 모습" # 사진 설명 포함
    assert_includes request_bodies_last, "오늘 구운 소금빵"      # 캡션 예시 포함
    assert_includes request_bodies_last, "게시글 캡션 예시"
    assert result.ok?
    assert_equal "갓 구운 소금빵이 나왔어요 🥐 #소금빵", result.caption
    assert_nil result.message
    assert_equal "draft", @draft.reload.status # 서비스는 상태를 건드리지 않는다
  end

  test "메모가 있으면 프롬프트에 포함한다" do
    @draft.update!(memo: "오후 3시 판매 분량")
    stub_z_ai_capturing(caption_content("캡션"))
    service.call
    assert_includes request_bodies_last, "오후 3시 판매 분량"
  end

  test "예시 캡션이 없어도 사진 설명만으로 생성한다" do
    stub_z_ai_capturing(caption_content("첫 게시글 캡션"))
    result = service.call
    assert result.ok?
    assert_equal "첫 게시글 캡션", result.caption
    refute_includes request_bodies_last, "게시글 캡션 예시" # 예시 섹션 생략
  end

  test "blank 응답은 1회 재시도해 성공한다(GEN-010 준용)" do
    stub_z_ai_capturing(caption_content(""), caption_content("두 번째 캡션"))
    result = service.call
    assert result.ok?
    assert_equal "두 번째 캡션", result.caption
    assert_equal 2, @captured_bodies.size # 재시도 1회 — 상한 준수
  end

  test "길이 초과 응답은 더 짧게 1회 재생성해 성공한다" do
    stub_z_ai_capturing(caption_content("맛" * 2201), caption_content("짧은 캡션"))
    result = service.call
    assert result.ok?
    assert_equal "짧은 캡션", result.caption
    assert_includes request_bodies_last, "더 짧게" # 재생성 요청에 단축 지시 포함
  end

  test "2회 모두 blank이면 실패 Result를 반환한다" do
    stub_z_ai_capturing(caption_content(""), caption_content(""))
    result = service.call
    refute result.ok?
    assert_nil result.caption
    assert result.message.present?
    assert_equal 2, @captured_bodies.size
  end

  test "Z.ai 오류는 재시도 없이 실패 Result를 반환한다(SEC-004 — 사유 분류만 메시지에)" do
    stub = WebMock.stub_request(:post, ExternalApiStubs::Z_AI_ENDPOINT).with do |request|
      @captured_bodies << request.body
      true
    end
    stub.to_return(status: 401, body: JSON.generate({ "error" => { "code" => "1002", "message" => "인증 실패" } }),
                   headers: { "Content-Type" => "application/json" })
    result = service.call
    refute result.ok?
    assert result.message.present?
    refute_includes result.message, "인증 실패" # 응답 본문을 메시지에 넣지 않는다(SEC-004)
    assert_equal 1, @captured_bodies.size # 재시도 없음(GEN-012 준용)
  end
end
