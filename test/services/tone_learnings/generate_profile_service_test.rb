# frozen_string_literal: true

require "test_helper"

module ToneLearnings
  class GenerateProfileServiceTest < ActiveSupport::TestCase
    def setup
      @setting = BotSetting.current
      @client = CollectionTestData::FakeZAiClient.new(content: CollectionTestData.profile_json)
    end

    def service(client: @client, setting: @setting)
      ToneLearnings::GenerateProfileService.new(setting: setting, client: client)
    end

    test "7항목 응답을 항목명 7줄 텍스트로 만든다" do
      # PRD 10.2 — 정상
      CollectionTestData.create_example_pair!(comment_text: "좋아요!", reply_text: "감사합니다 😊")

      result = service.call

      lines = result.profile.split("\n")
      assert_equal 7, lines.size
      ToneLearnings::PROFILE_KEYS.each_with_index do |key, i|
        label = ToneLearnings::PROFILE_LABELS[key]
        assert_equal true, lines[i].start_with?("#{label}: "), "키 #{key}의 항목명 순서가 PROFILE_KEYS와 다르다"
        assert_not lines[i].split(": ", 2)[1].blank?
      end
      assert_equal 1, result.example_count
    end

    test "요청은 설정의 모델·max_tokens 4000을 쓰고 시스템 메시지에 7개 키가 모두 있다" do
      # PRD 10.2 — 요청 값
      @setting.update!(ai_model: "glm-5.3")
      CollectionTestData.create_example_pair!

      service.call

      request = @client.requests[0]
      assert_equal "glm-5.3", request[:model]
      assert_equal ToneLearnings::PROFILE_MAX_TOKENS, request[:max_tokens]
      ToneLearnings::PROFILE_KEYS.each do |key|
        assert_includes request[:system], key
      end
    end

    test "입력은 최신 50쌍만 보낸다" do
      # PRD 10.2 — PROFILE_INPUT_LIMIT 경계
      50.times { |i| CollectionTestData.create_example_pair!(reply_text: "쌍#{i}") }
      CollectionTestData.create_example_pair!(replied_at: 3.hours.ago, reply_text: "가장 최신 쌍")
      CollectionTestData.create_example_pair!(replied_at: 10.days.ago, reply_text: "가장 오래된 쌍")

      service.call

      user = @client.requests[0][:user]
      assert_includes user, "가장 최신 쌍"
      assert_not_includes user, "가장 오래된 쌍"
      assert_equal 50, user.scan("답글: ").size
    end

    test "각 본문은 500자까지만 보낸다(경계)" do
      # PRD 10.2 — TEXT_LIMIT
      CollectionTestData.create_example_pair!(
        comment_text: "댓" * 500 + "넘치는 부분", reply_text: "답" * 499 + "!"

      )

      service.call

      user = @client.requests[0][:user]
      assert_includes user, "댓글: #{"댓" * 500}\n"
      assert_not_includes user, "넘치는 부분"
    end

    test "방문자 아이디는 요청에 없고 @멘션은 '@아이디'로 바뀐다(SEC-005)" do
      # SEC-005
      CollectionTestData.create_example_pair!(
        comment_text: "@fan1 @fan.two 안녕하세요!", reply_text: "@fan1 감사합니다 😊"
      )

      service.call

      user = @client.requests[0][:user]
      assert_includes user, "@아이디"
      assert_not_includes user, "@fan1"
      assert_not_includes user, "@fan.two"
      assert_not_includes user, CollectionTestData::OWNER_USERNAME
    end

    test "마크다운 코드 펜스로 감싼 JSON도 성공한다" do
      # PRD 10.2 — 응답 형식 관용
      CollectionTestData.create_example_pair!
      fenced = "```json\n#{CollectionTestData.profile_json}\n```"
      client = CollectionTestData::FakeZAiClient.new(content: fenced)

      result = service(client: client).call

      assert_equal 7, result.profile.split("\n").size
    end

    test "키 하나가 빠진 응답은 ZAi::ResponseError로 실패한다" do
      # PRD 10.2 — 예외
      CollectionTestData.create_example_pair!
      missing = JSON.parse(CollectionTestData.profile_json).except("avoid")

      assert_raises(ZAi::ResponseError) do
        service(client: CollectionTestData::FakeZAiClient.new(content: JSON.generate(missing))).call
      end
    end

    test "값이 빈 문자열인 항목이 있으면 실패한다" do
      # PRD 10.2 — 7항목이 모두 빈 문자열이 아니어야 한다
      CollectionTestData.create_example_pair!
      blanked = JSON.parse(CollectionTestData.profile_json).merge("emoji" => "")

      assert_raises(ZAi::ResponseError) do
        service(client: CollectionTestData::FakeZAiClient.new(content: JSON.generate(blanked))).call
      end
    end

    test "JSON이 아닌 응답은 실패한다" do
      # PRD 10.2 — 예외
      CollectionTestData.create_example_pair!

      assert_raises(ZAi::ResponseError) do
        service(client: CollectionTestData::FakeZAiClient.new(content: "안녕하세요, 말투를 분석했습니다")).call
      end
    end

    test "최상위가 배열인 응답은 실패한다" do
      # PRD 10.2 — 예외
      CollectionTestData.create_example_pair!
      array_json = JSON.generate([ JSON.parse(CollectionTestData.profile_json) ])

      assert_raises(ZAi::ResponseError) do
        service(client: CollectionTestData::FakeZAiClient.new(content: array_json)).call
      end
    end

    test "예시가 0쌍이면 AI를 호출하지 않고 ZAi::ResponseError로 실패한다" do
      # LRN-004 — 예외
      assert_raises(ZAi::ResponseError) { service.call }
      assert_empty @client.requests
    end
  end
end
