# frozen_string_literal: true

# 게시글 — F4 수집 대상(PRD 11.2). 연결과 독립적이며 instagram_account_id로 범위를 정한다(ACC-006).
class InstagramPost < ApplicationRecord
  # 수집에서 제외하는 게시물 유형(스토리) — PRD 11.2
  EXCLUDED_PRODUCT_TYPES = %w[STORY].freeze
  # 댓글 수에 변동이 없어도 다시 조회하는 주기
  REFRESH_INTERVAL = 1.hour
  # 조회 실패 후 재시도까지 기다리는 시간(게시글별 — PRD 10.3)
  POST_ERROR_RETRY_AFTER = 1.hour
  # 일시적 오류 코드 — 재시도 상한과 무관하게 바로 다시 시도한다
  TRANSIENT_ERROR_CODE = "transient"

  has_many :instagram_comments, dependent: :restrict_with_error

  validates :instagram_media_id, presence: true, uniqueness: true
  validates :instagram_account_id, presence: true
  validates :posted_at, presence: true

  scope :for_account, ->(account_id) { where(instagram_account_id: account_id.to_s) }
  scope :posted_since, ->(since) { where(posted_at: since..) }
  scope :newest_first, -> { order(posted_at: :desc, id: :desc) }

  # 스토리는 수집 대상에서 제외한다(대소문자 무시).
  def story?
    EXCLUDED_PRODUCT_TYPES.include?(media_product_type.to_s.upcase)
  end

  # 새로고침 조회가 필요한가 — 커서가 남았거나, 한 번도 조회하지 않았거나, 주기가 지났으면 대상(PRD 11.2)
  def refresh_due?(at: Time.current)
    scan_cursor.present? || scanned_at.nil? || scanned_at <= at - REFRESH_INTERVAL
  end

  # 변경 조회가 필요한가 — API 댓글 수가 있고, 커서가 없고, 저장된 댓글 수와 다를 때.
  # API가 댓글 수를 주지 않으면(nil) 비교할 수 없으니 새로고침 판정에 맡긴다(COL-007).
  def change_scan_due?(api_count:)
    api_count.present? && scan_cursor.blank? && comments_count != api_count.to_i
  end

  # 조회 재시도가 가능한가 — 실패한 적이 없거나, 일시 오류이거나, 대기 시간이 지났으면 가능
  def scan_retryable?(at: Time.current)
    scan_failed_at.nil? || scan_error_code == TRANSIENT_ERROR_CODE || scan_failed_at <= at - POST_ERROR_RETRY_AFTER
  end

  def record_scan_failure!(code:, at: Time.current)
    update!(scan_error_code: code.to_s, scan_failed_at: at)
  end
end
