# frozen_string_literal: true

# 말투 학습 잡 — ① 학습 예시 만들기 ② 말투 프로필 생성을 차례로 한다(PRD F3 구현 방식).
# 실행 시점 세 곳(연결 검사 통과 직후·주 1회·'다시 학습' 버튼)이 같은 잡을 쓴다(LRN-006).
class LearnToneJob < ApplicationJob
  queue_as :default
  # Z.ai 한도·일시 오류와 Instagram 일시 오류만 30초 뒤 1회 재시도한다(GEN-010·GEN-012, PRD 10.3).
  retry_on ZAi::RateLimitError, ZAi::TransientError, Instagram::TransientError,
           wait: 30.seconds, attempts: 2 do |job, error|
    job.fail_learning(error)   # 재시도까지 실패 — 실패로 기록한다
  end

  def perform
    setting = BotSetting.current
    # 중복 실행 방지 — 선점은 원자적이다(LRN-006). 재시도 실행(executions >= 2)은 이전 실행의 이어짐이므로
    # 무조건 진행하고, 10분 넘게 '학습 중'이면 끊긴 것으로 보고 진행한다.
    return unless setting.claim_learning!(at: Time.current, force: executions >= 2)

    connection = InstagramConnection.current
    if connection.nil?
      fail_with("unconnected")
      return
    end
    if connection.computed_status == "error"
      fail_with("connection_broken") # ACC-005 — 오류 연결로는 API를 부르지 않는다(수집 시작 가드와 같은 취지)
      return
    end

    build = ToneLearnings::BuildExamplesService.new(connection: connection).call(bot_on: setting.bot_on?)
    setting.update!(learning_post_count: build.post_count)   # 예시는 갱신됐다 — 프로필이 실패해도 범위는 남는다(LRN-008)

    if build.example_count.zero?
      setting.fail_learning!(code: "no_examples", message: ToneLearnings::FAILURE_MESSAGES.fetch("no_examples"))
      return   # 쌍이 0이면 AI를 부르지 않고 끝낸다(LRN-004)
    end

    profile = ToneLearnings::GenerateProfileService.new(setting: setting).call
    setting.update!(tone_profile: profile.profile)   # 프로필은 성공했을 때만 덮어쓴다(LRN-008)
    setting.finish_learning!(at: Time.current, post_count: build.post_count)
  rescue ZAi::ConfigurationError,
         ZAi::AuthenticationError,
         ZAi::BalanceError,
         ZAi::SensitiveContentError,
         ZAi::InvalidRequestError,
         ZAi::ResponseError,
         Instagram::ApiError,
         CommentCollections::Paused,
         CommentCollections::ConnectionBroken,
         ActiveRecord::RecordNotFound => error
    # 재시도 대상(RateLimitError·TransientError)은 아래 절에서 다시 던진다 — perform 밖으로 나가야 retry_on이 재시도한다.
    fail_learning(error)
  rescue ZAi::RateLimitError, ZAi::TransientError, Instagram::TransientError
    raise   # 30초 뒤 1회 재시도(GEN-010·GEN-012, PRD 10.3) — 상태는 재시도 때까지 '학습 중'으로 남는다
  rescue StandardError => error
    Rails.error.report(error, handled: true, severity: :error)
    fail_learning(error)   # 분류 밖 오류도 '학습 중'으로 남지 않게 실패로 마감한다
  end

  # 오류를 실패 코드·안내 문구로 바꿔 학습 실패로 기록한다(retry_on 콜백에서도 쓴다).
  def fail_learning(error)
    code = failure_code(error)
    fail_with(code)
  end

  private

  # 실패 코드로 학습을 실패 마감한다.
  def fail_with(code)
    BotSetting.current.fail_learning!(code: code, message: ToneLearnings::FAILURE_MESSAGES.fetch(code))
  end

  # 오류 → 실패 코드. 부모 클래스(ZAi::Error·Instagram::Error)는 자식보다 뒤에 둔다.
  def failure_code(error)
    case error
    when ZAi::ConfigurationError then "ai_key_missing"
    when ZAi::AuthenticationError then "ai_authentication"
    when ZAi::BalanceError then "ai_balance"
    when ZAi::SensitiveContentError then "ai_sensitive"
    when ZAi::InvalidRequestError then "ai_invalid_request"
    when ZAi::RateLimitError then "ai_rate_limited"
    when ZAi::TransientError then "ai_temporary"
    when Instagram::TransientError then "instagram_temporary"
    when Instagram::Error then "instagram_error"
    when CommentCollections::Paused then "collection_paused"
    when CommentCollections::ConnectionBroken, ActiveRecord::RecordNotFound then "connection_broken"
    when ZAi::Error then "ai_response"
    else "error"
    end
  end
end
