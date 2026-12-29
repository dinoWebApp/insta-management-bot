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

  # --- 음식 이모지 규칙 후처리(10.2 ⑤ — 2026-12-28 "나박김치" 실측) ---

  test "음식 키워드 뒤 무관한 이모지를 해당 음식 이모지로 교체한다(나박김치🍳→🥬)" do
    stub_z_ai_capturing(caption_content("나박김치🍳 소고기 육전 부친 날 🥩"))
    result = service.call
    assert result.ok?
    assert_equal "나박김치🥬 소고기 육전 부친 날 🥩", result.caption
  end

  test "새우 뒤 이모지는 🍤를 유지하고 🍣였다면 🍤로 교체한다(2026-12-28 실측)" do
    assert_equal "새우 버섯 볶음🍤", service.send(:apply_food_emoji_rules, "새우 버섯 볶음🍤")
    assert_equal "새우 버섯 볶음🍤", service.send(:apply_food_emoji_rules, "새우 버섯 볶음🍣")
  end

  test "매핑 없는 키워드의 이모지와 키워드 밖 이모지는 유지한다(운영자 말투)" do
    caption = "오이 무침🥒 시원하게 완성 🍽️"
    assert_equal caption, service.send(:apply_food_emoji_rules, caption)
  end

  test "이모지 후처리는 멱등이다(2회 적용 동일)" do
    once = service.send(:apply_food_emoji_rules, "나박김치🍳 소금빵🥐 오이 무침🥒")
    twice = service.send(:apply_food_emoji_rules, once)
    assert_equal once, twice
    assert_includes once, "나박김치🥬"
    assert_includes once, "소금빵🍞"
    assert_includes once, "오이 무침🥒"
  end

  test "교정된 캡션이 길이 기준 안이면 그대로 반환한다(교정 후 문구가 가드·반환 대상)" do
    caption = "나박김치🍳 " + "가" * 2180
    stub_z_ai_capturing(caption_content(caption))
    result = service.call
    assert result.ok?
    assert_equal "나박김치🥬 " + "가" * 2180, result.caption
  end

  test "캡션에는 음식 이모지를 추가하지 않는다(교체만 — v1 최소 변경)" do
    caption = "나박김치는 오늘의 반찬이에요"
    assert_equal caption, service.send(:apply_food_emoji_rules, caption)
  end

  test "끝 교체는 첫 매칭 규칙의 이모지로 1회다 — 공용 그룹(🍴)이 앞선 음식 교정을 덮지 않는다" do
    # "메뉴"는 공용 그룹(🍴) 키워드 — RULES 순서상 나박김치의 🥬(김치)가 첫 매칭이므로 🥬로 교체
    assert_equal "오늘의 메뉴는 나박김치🥬", service.send(:apply_food_emoji_rules, "오늘의 메뉴는 나박김치🍽️")
    assert_equal "오늘 맛집 탐방 나박김치 최고🥬", service.send(:apply_food_emoji_rules, "오늘 맛집 탐방 나박김치 최고🍽️")
    # 이미 올바른 🥬는 🍴로 되돌리지 않는다(교정 보존)
    assert_equal "오늘의 간식은 나박김치🥬", service.send(:apply_food_emoji_rules, "오늘의 간식은 나박김치🥬")
    # 특정 음식 규칙이 없는 순수 공용 케이스는 첫 매칭(🍴) 이모지로 교체된다(공용 그룹이 첫 매칭이면 🍴)
    assert_equal "오늘 간식 준비 완료🍴", service.send(:apply_food_emoji_rules, "오늘 간식 준비 완료🍩")
  end

  test "캡션 예시의 @멘션을 마스킹해 프롬프트에 담는다(SEC-005)" do
    InstagramPost.create!(instagram_account_id: account_id,
                          instagram_media_id: "media-mention-#{SecureRandom.hex(4)}", media_type: "IMAGE",
                          media_product_type: "FEED", caption: "맛집 투어 @foodlover 와 함께했어요",
                          posted_at: Time.current - 1.day)
    stub_z_ai_capturing(caption_content("캡션"))

    service.call

    assert_includes request_bodies_last, "@아이디"       # 마스킹 치환
    refute_includes request_bodies_last, "@foodlover"   # 실제 아이디 미전송
  end
end
