# frozen_string_literal: true

module ToneLearnings
  # 말투 학습 요약 조회 — F3 화면용(PRD 9.5). 뷰에서 쿼리하지 않도록 결과 객체로 넘긴다.
  class SummaryQuery
    Result = Struct.new(:state, :learned_at, :example_count, :post_count, :profile, :error_message,
                        :reference_examples, :insufficient_examples, :tone_guide_present,
                        keyword_init: true)

    def initialize(connection:, now: Time.current)
      @connection = connection
      @now = now
    end

    def call
      if @connection.nil?
        return Result.new(state: "unconnected", learned_at: nil, example_count: 0, post_count: nil,
                          profile: nil, error_message: nil, reference_examples: [],
                          insufficient_examples: true, tone_guide_present: false)
      end

      setting = BotSetting.current
      Result.new(
        state: setting.learning_display_state(at: @now),
        learned_at: setting.learned_at,
        example_count: ToneExample.count,
        post_count: setting.learning_post_count,
        profile: setting.tone_profile,
        error_message: setting.learning_error_message,
        reference_examples: ToneExample.newest_first.limit(ToneLearnings::REFERENCE_EXAMPLE_COUNT).to_a,
        insufficient_examples: ToneExample.count < ToneLearnings::MIN_EXAMPLES,
        tone_guide_present: setting.tone_guide.present?
      )
    end
  end
end
