class InstagramConnection < ApplicationRecord
  STATUSES = %w[active check_failed error].freeze

  has_many :instagram_connection_checks, dependent: :destroy
  encrypts :access_token                    # SEC-004 — 저장 시 암호화, 로그에서 자동 필터

  validates :singleton_key, presence: true, uniqueness: true
  validates :instagram_account_id, presence: true, uniqueness: true
  validates :username, :token_last4, :token_issued_at, :status, :connected_at, presence: true
  validates :token_last4, length: { is: 4 }
  validates :status, inclusion: { in: STATUSES }

  # 연결은 1행. 없으면 nil이 곧 '연결 안 됨'(8.2).
  def self.current = first

  # 연결 확인 결과를 기록한다(ACC-003 — 하루 2회 정기 확인, '지금 확인').
  def record_check!(state:, code: nil, message: nil)
    update!(last_check_state: state, last_check_attempted_at: Time.current,
            last_check_error_code: code, last_check_error_message: message)
  end

  # 8.2 판정 — 우선순위: 오류 > 확인 실패 > 정상.
  def computed_status
    return "error" if last_error_code.present?
    return "check_failed" if last_check_state == "failed"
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
