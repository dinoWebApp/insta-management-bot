# frozen_string_literal: true

require "test_helper"

module ToneLearnings
  class SummaryQueryTest < ActiveSupport::TestCase
    test "연결이 없으면 unconnected 요약을 돌려준다" do
      # DSH-004 — 예외
      result = ToneLearnings::SummaryQuery.new(connection: nil).call

      assert_equal "unconnected", result.state
      assert_equal 0, result.example_count
      assert_empty result.reference_examples
      assert_equal true, result.insufficient_examples
      assert_nil result.learned_at
      assert_nil result.post_count
      assert_nil result.profile
      assert_nil result.error_message
      assert_equal false, result.tone_guide_present
    end

    test "상태는 학습 상태의 화면 표시값을 따른다" do
      # 11.2 — running 표시
      connection = create_connection!
      setting = BotSetting.current
      setting.start_learning!(at: 1.minute.ago)

      assert_equal "running", ToneLearnings::SummaryQuery.new(connection: connection, now: Time.current).call.state
      # 10분 넘으면 '중단' 표시
      assert_equal "interrupted",
                   ToneLearnings::SummaryQuery.new(connection: connection, now: 11.minutes.from_now).call.state
    end

    test "참조 예시는 최신순 최대 12쌍이다(LRN-007)" do
      # LRN-007 — 경계
      connection = create_connection!
      15.times { |i| CollectionTestData.create_example_pair!(replied_at: (i + 1).days.ago, reply_text: "답글#{i}") }

      result = ToneLearnings::SummaryQuery.new(connection: connection).call

      assert_equal 12, result.reference_examples.size
      assert_equal "답글0", result.reference_examples.first.reply_text   # 최신(1일 전)이 먼저
      assert_equal 15, result.example_count
    end

    test "예시가 9쌍이면 부족 안내 대상이고 10쌍이면 아니다(LRN-004 경계)" do
      # LRN-004 — 경계
      connection = create_connection!
      9.times { CollectionTestData.create_example_pair!(reply_text: "답글-#{ToneExample.count}") }

      result = ToneLearnings::SummaryQuery.new(connection: connection).call
      assert_equal true, result.insufficient_examples

      CollectionTestData.create_example_pair!(reply_text: "10번째 답글")
      result = ToneLearnings::SummaryQuery.new(connection: connection).call
      assert_equal false, result.insufficient_examples
    end

    test "설정의 학습 결과 값(학습 시각·게시글 수·프로필·오류 문구·가이드 유무)을 따른다" do
      # 9.5 · DSH-004 — 정상
      connection = create_connection!
      setting = BotSetting.current
      setting.update!(tone_guide: "짧고 따뜻하게", tone_profile: "호칭·높임: 존댓말",
                      learning_post_count: 7)
      setting.finish_learning!(at: Time.zone.parse("2026-12-11 09:00"), post_count: 7)
      setting.fail_learning!(code: "ai_balance", message: ToneLearnings::FAILURE_MESSAGES.fetch("ai_balance"))
      2.times { CollectionTestData.create_example_pair! }

      result = ToneLearnings::SummaryQuery.new(connection: connection).call

      assert_equal "failed", result.state
      assert_equal Time.zone.parse("2026-12-11 09:00"), result.learned_at
      assert_equal 7, result.post_count
      assert_equal "호칭·높임: 존댓말", result.profile
      assert_equal ToneLearnings::FAILURE_MESSAGES.fetch("ai_balance"), result.error_message
      assert_equal true, result.tone_guide_present
    end
  end
end
