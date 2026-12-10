class InstagramConnectionCheck < ApplicationRecord
  STATES = %w[running passed failed].freeze
  STEP_RESULTS = %w[pending passed failed skipped].freeze
  STEP_COLUMNS = { 1 => :step_account, 2 => :step_media, 3 => :step_comments }.freeze
  # 검사 결과 8종(F2): 정상 / 권한 부족 / 토큰 무효·만료 / 계정 유형 미충족 / 계정 미연결 / 게시글 없음 / 계정 제한 / 한도·일시 오류 — 사용자에게 보이는 해결 방법 안내.
  ERROR_GUIDES = {
    "invalid_token" => "토큰이 유효하지 않거나 만료되었습니다. Meta 앱 대시보드에서 토큰을 다시 발급해 붙여넣어 주세요.",
    "permission_denied" => "필요한 권한이 없습니다. Meta 앱 대시보드의 API 설정에서 instagram_basic, instagram_manage_comments 권한이 포함된 구성을 선택한 뒤 토큰을 다시 발급해 주세요.",
    "account_type" => "전문가 계정(비즈니스·크리에이터)만 연결할 수 있습니다. 인스타그램에서 계정 유형을 전환한 뒤 토큰을 다시 발급해 주세요.",
    "no_account" => "토큰이 인스타그램 계정에 연결되어 있지 않습니다. Meta 앱 대시보드에서 본인 계정을 Instagram Tester로 추가하고, 인스타그램 웹에서 초대를 수락한 뒤 토큰을 다시 발급해 주세요.",
    "no_media" => "게시글이 없어 댓글 조회 권한을 확인할 수 없습니다. 게시글을 올린 뒤 다시 시도해 주세요.",
    "rate_limited" => "인스타그램 호출 한도를 초과했습니다. 잠시 뒤 다시 시도해 주세요.",
    "account_restricted" => "인스타그램 계정이 제한되어 있습니다. 인스타그램에서 계정 상태를 확인한 뒤 다시 시도해 주세요.",
    "temporary" => "일시 오류입니다. 잠시 후 다시 시도해 주세요."
  }.freeze

  STALE_AFTER = 10.minutes   # 이 시간을 넘겨까지 '검사 중'인 검사는 끊긴 것으로 본다(10.3)

  belongs_to :instagram_connection, optional: true
  encrypts :access_token                     # 검사용 토큰 — 검사가 끝나면 nil로 비운다(SEC-004)

  validates :state, inclusion: { in: STATES }
  validates :token_last4, presence: true, length: { is: 4 }
  validates :step_account, :step_media, :step_comments, inclusion: { in: STEP_RESULTS }
  validates :access_token, presence: true, on: :create
  validate :no_other_running_check, on: :create
  validate :token_last4_matches_token, on: :create

  scope :latest, -> { order(created_at: :desc, id: :desc) }
  scope :stale_running, -> { where(state: "running").where("started_at < ?", STALE_AFTER.ago) }

  # 제출된 토큰으로 '검사 중' 기록을 만든다. 토큰은 암호화해 두고 화면에는 마지막 4자리만 남긴다.
  def self.build_for_token(raw_token)
    token = raw_token.to_s.strip
    new(access_token: token, token_last4: token.last(4), state: "running",
        step_account: "pending", step_media: "pending", step_comments: "pending",
        started_at: Time.current)
  end

  def running? = state == "running"
  def finished? = !running?

  # 검사가 끊긴 상태로 남아 있는가
  def stale? = running? && started_at < STALE_AFTER.ago

  # 끊겨서 '검사 중'으로 남은 검사를 일시 오류 실패로 마감한다 — 검사용 토큰도 비워진다(SEC-004).
  def self.fail_stale_running!
    stale_running.find_each { |check| check.fail!(step_number: check.current_step_number || 3, error_code: "temporary") }
  end

  # 아직 끝나지 않은 첫 단계 번호(없으면 nil).
  def current_step_number
    STEP_COLUMNS.find { |_number, column| public_send(column) == "pending" }&.first
  end

  def pass_step!(number)
    update!(STEP_COLUMNS.fetch(number) => "passed")
  end

  # 검사 성공 — 검사용 토큰을 비운다.
  def pass!
    update!(state: "passed", finished_at: Time.current, access_token: nil)
  end

  # 단계 실패 — 실패 단계는 failed, 뒤 단계는 skipped. 검사용 토큰을 비운다.
  def fail!(step_number:, error_code:)
    attrs = STEP_COLUMNS.each_with_object({}) do |(number, column), result|
      result[column] = if number < step_number then "passed"
      elsif number == step_number then "failed"
      else "skipped"
      end
    end
    update!(attrs.merge(state: "failed", failed_step: step_number, error_code: error_code,
                        error_message: ERROR_GUIDES.fetch(error_code, ERROR_GUIDES.fetch("temporary")),
                        finished_at: Time.current, access_token: nil))
  end

  private

  def no_other_running_check
    return unless state == "running"

    exists = self.class.where(state: "running").where("started_at >= ?", STALE_AFTER.ago).where.not(id: id).exists?
    errors.add(:base, "이미 진행 중인 검사가 있습니다. 잠시 후 다시 시도해 주세요.") if exists
  end

  def token_last4_matches_token
    return if access_token.blank?
    errors.add(:token_last4, "이 토큰과 일치하지 않습니다") unless access_token.last(4) == token_last4
  end
end
