# 봇 설정(1행) — F9. 각 항목의 기본값·범위를 검증으로 지키고 범위 밖 값은 저장하지 않는다.
class BotSetting < ApplicationRecord
  MODES = %w[auto approval].freeze
  # JSON 모드를 지원하는 모델(PRD 10.2) — 기본값 glm-5.3-flash
  AI_MODELS = %w[glm-5.3-flash glm-5.3 glm-5.4].freeze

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
  def stop!
    update!(enabled: false)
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
