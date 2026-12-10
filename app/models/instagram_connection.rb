class InstagramConnection < ApplicationRecord
  STATUSES = %w[active expiring refresh_failed error].freeze
  EXPIRING_WINDOW = 7.days                  # 만료 임박 기준(ACC-004)
  ESTIMATED_TOKEN_LIFETIME = 60.days        # 앱 대시보드 발급 토큰의 만료 추정 상한(PRD 14장 #6)
  REFRESH_MIN_AGE = 24.hours                # 발급·갱신 후 24시간이 지나야 갱신할 수 있다(ACC-003)
  ACCOUNT_TYPES = %w[BUSINESS MEDIA_CREATOR].freeze   # 전문가 계정(ACC-001)

  has_many :instagram_connection_checks, dependent: :destroy
  encrypts :access_token                    # SEC-004 — 저장 시 암호화, 로그에서 자동 필터

  validates :singleton_key, presence: true, uniqueness: true
  validates :instagram_account_id, presence: true, uniqueness: true
  validates :username, :token_last4, :token_issued_at, :token_expires_at, :status, :connected_at, presence: true
  validates :token_last4, length: { is: 4 }
  validates :status, inclusion: { in: STATUSES }

  # 연결은 1행. 없으면 nil이 곧 '연결 안 됨'(8.2).
  def self.current = first

  def expired? = token_expires_at <= Time.current
  def expiring? = !expired? && token_expires_at <= EXPIRING_WINDOW.from_now
  # 갱신 이력이 없으면 만료 시각이 추정치다(연결 시각 + 60일).
  def expiry_estimated? = token_refreshed_at.nil?

  def days_until_expiry
    [ ((token_expires_at - Time.current) / 1.day).ceil, 0 ].max
  end

  # 마지막 발급(교체)·갱신 시각
  def last_token_issued_at = token_refreshed_at || token_issued_at

  # 지금 갱신할 수 있는가 — 마지막 발급·갱신 후 24시간이 지났는지(ACC-003). 갱신 잡과 화면 안내가 같은 기준을 쓴다.
  def refreshable? = last_token_issued_at <= REFRESH_MIN_AGE.ago

  # 8.2 판정 — 우선순위: 오류 > 갱신 실패 > 만료 임박 > 정상.
  def computed_status
    return "error" if last_error_code.present? || expired?
    return "refresh_failed" if last_refresh_state == "failed"
    return "expiring" if expiring?
    "active"
  end

  # 상태를 다시 판정해 저장한다. '오류'(토큰 무효·권한 부족·계정 유형 미충족·만료)면 봇을 멈춘다(ACC-005, 8.2).
  # 봇 정지는 이 메서드 한 곳에서 한다 — 오류를 기록하는 어느 경로든 상태 재판정을 거치므로 여기서 걸린다.
  def recompute_status!
    update!(status: computed_status)
    BotSetting.current.stop! if status == "error"
  end

  # 토큰 무효·만료·권한 부족 등 연결이 끊기는 오류를 기록한다(ACC-005 감시 지점).
  def mark_broken!(code:, message:)
    update!(last_error_code: code.to_s, last_error_message: message)
    recompute_status!
  end

  # 호출 한도 사용 비율(응답 헤더 X-Business-Use-Case-Usage) — 10.1.1.
  def record_api_usage!(usage)
    return unless usage.is_a?(Hash) && usage[:call_count].present?
    update!(api_usage_percent: usage[:call_count].round, api_usage_checked_at: Time.current)
  end
end
