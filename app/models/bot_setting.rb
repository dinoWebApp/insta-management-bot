# 봇 설정(1행) — F9. 각 항목의 기본값·범위를 검증으로 지키고 범위 밖 값은 저장하지 않는다.
class BotSetting < ApplicationRecord
  MODES = %w[auto approval].freeze
  # JSON 모드를 지원하는 모델(PRD 10.2) — 기본값 glm-5.3-flash
  AI_MODELS = %w[glm-5.3-flash glm-5.3 glm-5.4].freeze
  # 말투 학습 실행 상태 — running 진행 중 / succeeded 완료 / failed 실패(nil은 아직 한 번도 안 함)
  LEARNING_STATES = %w[running succeeded failed].freeze
  # 학습이 끊긴 것으로 보는 시간 — 실행 중 표시가 이보다 오래 되면 '중단'으로 판정한다(PRD 11.2)
  LEARNING_STALE_AFTER = 10.minutes

  validates :singleton_key, presence: true, uniqueness: true
  validates :enabled, inclusion: { in: [ true, false ] }
  validates :mode, presence: true, inclusion: { in: MODES }
  validates :collection_interval_minutes, presence: true,
                                          numericality: { only_integer: true, in: 1..15 }
  validates :target_post_days, presence: true,
                               numericality: { only_integer: true, in: 7..90 }
  validates :reply_validity_hours, presence: true,
                                   numericality: { only_integer: true, in: 1..72 }
  validates :hourly_send_limit, presence: true,
                                numericality: { only_integer: true, in: 1..100 }
  validates :reply_max_length, presence: true,
                               numericality: { only_integer: true, in: 50..1000 }
  validates :tone_guide, length: { maximum: 2000 }, allow_nil: true
  validates :ai_model, presence: true, inclusion: { in: AI_MODELS }
  validates :learning_state, inclusion: { in: LEARNING_STATES }, allow_nil: true
  validates :blocked_usernames, :blocked_keywords, presence: true
  validate :blocked_lists_are_string_arrays

  before_validation :normalize_blocked_lists

  # 설정은 1행이다. 없으면 기본값으로 만든다 — 동시 생성 경합은 DB 유니크 제약(singleton_key)이 받아준다.
  def self.current
    first || begin
      create!
    rescue ActiveRecord::RecordNotUnique
      first!
    end
  end

  # 연결 끊김·계정 제한 등으로 봇을 멈춘다(ACC-005·RPL-010). 운영자가 원인을 해결한 뒤 다시 켠다.
  # 수집·학습·발송의 모든 자동 정지가 이 한 곳을 지나므로 여기서 정지 시각을 기록한다(RPL-010) —
  # 운영자 수동 끄기(DisableService)는 auto_stopped_at을 건드리지 않는다.
  def stop!
    update!(enabled: false, auto_stopped_at: Time.current)
  end

  # 차단 사용자 목록 — '@'를 떼고 소문자로 정규화해 저장한다.
  def blocked_username_list
    parse_list(blocked_usernames)
  end

  def blocked_username_list=(values)
    self.blocked_usernames = dump_list(values, strip_at_sign: true)
  end

  # 차단 키워드 목록 — 앞뒤 공백만 제거한다.
  def blocked_keyword_list
    parse_list(blocked_keywords)
  end

  def blocked_keyword_list=(values)
    self.blocked_keywords = dump_list(values)
  end

  def bot_on?
    enabled?
  end

  # 말투 학습 실행 상태 관리 — F3(PRD 11.2).

  def learning_running?
    learning_state == "running"
  end

  # 실행 중 표시가 10분을 넘게 되어 있으면 끊긴 것으로 본다(잡 재시작 등).
  def learning_stale?(at: Time.current)
    learning_running? && (learning_started_at.nil? || learning_started_at < at - LEARNING_STALE_AFTER)
  end

  def start_learning!(at: Time.current)
    update!(learning_state: "running", learning_started_at: at)
  end

  # 학습 실행을 선점한다 — 이미 10분 안에 시작된 학습이 있으면 false를 돌려 중복 실행을 막는다
  # (원자적 조건부 UPDATE, LRN-006). force(재시도 실행)면 선점 조건을 거치지 않고 바로 실행 중으로 바꾼다.
  def claim_learning!(at: Time.current, force: false)
    scope = self.class.where(id: id)
    unless force
      scope = scope.where(
        "learning_state IS NULL OR learning_state != ? OR learning_started_at IS NULL OR learning_started_at < ?",
        "running", at - LEARNING_STALE_AFTER
      )
    end
    scope.update_all(learning_state: "running", learning_started_at: at) == 1
  end

  def finish_learning!(at:, post_count:)
    update!(
      learning_state: "succeeded",
      learned_at: at,
      learning_error_code: nil,
      learning_error_message: nil,
      learning_post_count: post_count
    )
  end

  def fail_learning!(code:, message:)
    update!(learning_state: "failed", learning_error_code: code.to_s, learning_error_message: message)
  end

  # 화면 표시용 상태 — running은 끊김 여부에 따라 '중단(interrupted)' 또는 '진행 중(running)',
  # 한 번도 실행하지 않았으면 'never'.
  def learning_display_state(at: Time.current)
    if learning_running?
      learning_stale?(at:) ? "interrupted" : "running"
    else
      learning_state || "never"
    end
  end

  private

  # JSON 배열 문자열(예: ["spam", "ad"])로 저장한다. 빈 문자열 제거, 중복 제거, 빈 목록은 "[]".
  def dump_list(values, strip_at_sign: false)
    items = Array(values).map do |value|
      item = value.to_s.strip
      item = item.delete_prefix("@") if strip_at_sign
      item.downcase
    end
    items.reject(&:blank?).uniq.then { |list| JSON.generate(list) }
  end

  def parse_list(json)
    JSON.parse(json.to_s)
  rescue JSON::ParserError
    []
  end

  def normalize_blocked_lists
    self.blocked_usernames ||= "[]"
    self.blocked_keywords ||= "[]"
  end

  def blocked_lists_are_string_arrays
    %i[blocked_usernames blocked_keywords].each do |column|
      parsed = begin
        JSON.parse(public_send(column))
      rescue JSON::ParserError, TypeError
        nil
      end
      unless parsed.is_a?(Array) && parsed.all? { |item| item.is_a?(String) }
        errors.add(column, "은(는) 문자열 배열이어야 합니다")
      end
    end
  end
end
