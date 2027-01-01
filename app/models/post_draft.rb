# frozen_string_literal: true

# 게시글 생성(F10) 초안 — 사진(JPEG 1~10장) + 사진 설명으로 AI 캡션 초안을 만들고
# 운영자 승인 뒤 캐러셀로 인스타에 발행한다(PUB-001).
# 상태 모델: draft(작성 중) → generating(초안 생성 중) → draft(생성 완료) →
# approved(승인) → publishing(발행 중) → published(발행 완료) / failed(사유 보존).
# 이미지는 storage/uploads/<image_token>/<n>.jpg 파일로 저장한다(Active Storage 미사용).
class PostDraft < ApplicationRecord
  STATUSES = %w[draft generating approved scheduled publishing published failed].freeze
  # 발행 실패 사유(PUB-004): permission·rate_limit은 재시도 불가, temporary는 재발행 가능.
  FAILURE_KINDS = %w[permission rate_limit temporary].freeze
  MAX_IMAGES = 10
  # publishing이 이 시간을 넘게 유지되면 잡이 중단된 것으로 본다(발행 폴링 상한 2분 + 여유).
  STALE_PUBLISHING_AFTER = 10.minutes

  validates :description, presence: true
  validates :images_count, presence: true,
                           numericality: { only_integer: true, greater_than_or_equal_to: 0,
                                           less_than_or_equal_to: MAX_IMAGES }
  validates :status, presence: true, inclusion: { in: STATUSES }

  before_validation :assign_image_token

  # === 상태 전이 (플랜 8장 확장) ===

  # draft → generating — 초안 생성 시작(A웨이브 잡이 호출).
  def mark_generating!
    transition_status!(from: "draft", to: "generating")
  end

  # generating → draft — 생성 완료. caption을 갱신하고, 기존 caption이 있으면 이력에 남긴다.
  def apply_caption!(text)
    raise InvalidTransition, "generating 상태에서만 캡션을 반영할 수 있습니다 (현재: #{status})" unless status == "generating"

    if caption.present?
      caption_history << { "text" => caption, "at" => Time.current.utc.iso8601 }
    end
    self.caption = text
    self.status = "draft"
    save!
  end

  # generating → draft — 캡션 생성 실패 시 원복(웨이브 A). Z.ai 실패 경로는
  # 발행 실패가 아니므로 failure_kind를 쓰지 않는다.
  def mark_draft!
    transition_status!(from: "generating", to: "draft")
  end

  # draft → approved — 운영자 승인(PUB-001).
  def approve!
    transition_status!(from: "draft", to: "approved")
  end

  # approved → scheduled — 예약 발행 등록(PUB-007). at이 미래가 아니면 거절한다.
  # scheduled 상태에서 다시 호출하면 예약 시각을 갱신한다(예약 변경).
  def schedule!(at)
    raise InvalidTransition, "승인 상태에서만 예약할 수 있습니다 (현재: #{status})" unless %w[approved scheduled].include?(status)
    raise InvalidTransition, "예약 시각은 현재보다 미래여야 합니다" if at.blank? || at <= Time.current

    self.scheduled_at = at
    self.status = "scheduled"
    save!
  end

  # scheduled → approved — 예약 취소. 예약 시각도 비운다.
  def cancel_schedule!
    transition_status!(from: "scheduled", to: "approved")
    update!(scheduled_at: nil)
  end

  # scheduled이고 예약 시각이 지났는가 — 예약 스캔 잡이 발행 큐잉 판정에 쓴다.
  def publish_due?
    status == "scheduled" && scheduled_at.present? && scheduled_at <= Time.current
  end

  # approved·scheduled → publishing — 발행 시작(B웨이브). scheduled도 예약 시각이
  # 지났다면 발행 체인에 들어갈 수 있다(PUB-007).
  def mark_publishing!
    unless %w[approved scheduled].include?(status)
      raise InvalidTransition, "approved·scheduled 상태에서만 전환할 수 있습니다 (현재: #{status})"
    end

    update!(status: "publishing")
  end

  # publishing → published — Instagram이 성공 응답(id)을 돌려준 직후에만 호출된다.
  # 성공 확인 전 '발행 완료' 표시는 금지다(PUB-002 — RPL-007 준용).
  def mark_published!
    transition_status!(from: "publishing", to: "published")
    update!(published_at: Time.current)
  end

  # 발행 실패 기록(PUB-004). publishing → failed로 고정하되, temporary는
  # approved로 되돌려 재발행이 가능하게 한다(사유는 failure_kind·failure_message에 보존).
  # scheduled(CRITICAL-1 — 예약 발행 가드 실패)도 temporary면 예약을 해제해
  # approved+scheduled_at nil로 복귀시킨다 — 두지 않으면 스캔 잡이 매분 재큐잉 루프에 빠진다.
  # permission·rate_limit은 failed로 고정한다. 그 외 상태(예: 잡 중단 후 재실행)에서는
  # 상태를 바꾸지 않고 사유만 남긴다.
  def fail!(kind, message)
    raise ArgumentError, "알 수 없는 실패 사유입니다: #{kind}" unless FAILURE_KINDS.include?(kind)

    if status == "publishing" || status == "scheduled"
      self.status = kind == "temporary" ? "approved" : "failed"
      self.scheduled_at = nil if status == "approved"
    end
    self.failure_kind = kind
    self.failure_message = message
    save!
  end

  # 일시 오류라 재발행할 수 있는 실패인가(PUB-004).
  def retryable_failure?
    failure_kind == "temporary"
  end

  # 발행 잡이 media_publish 성공 직후 mark_published! 전에 죽으면(배포 SIGTERM 등)
  # publishing이 영구 남는다 — 이 시간(STALE_PUBLISHING_AFTER)을 넘긴 publishing 행을
  # approved로 복귀시키고 사유를 남겨 [다시 발행]이 가능하게 한다. 화면 조회 시 호출한다
  # (InstagramConnectionCheck.fail_stale_running! 패턴 준용).
  def self.fail_stale_publishing!
    where(status: "publishing").where(updated_at: ..STALE_PUBLISHING_AFTER.ago).find_each do |draft|
      draft.fail!("temporary", "발행이 중단되었습니다 — 다시 발행해 주세요")
    end
  end

  # === 이미지 헬퍼 ===

  # n번째 이미지(1부터)의 저장 경로 — storage/uploads/<image_token>/<n>.jpg.
  def image_path_on_disk(n)
    File.join(uploads_root, image_token.to_s, "#{n}.jpg")
  end

  # Instagram 컨테이너 생성에 넘길 공개 URL — Instagram이 이 URL을 직접 읽어 사진을 가져간다.
  def image_url(n)
    "#{Rails.configuration.x.public_base_url}/uploads/#{image_token}/#{n}"
  end

  def images_full?
    images_count >= MAX_IMAGES
  end

  # destroy 전에 호출해 이미지 디렉터리를 함께 지운다(뷰·컨트롤러 경유).
  def cleanup_images!
    FileUtils.rm_rf(File.join(uploads_root, image_token.to_s))
  end

  class InvalidTransition < StandardError; end

  private

  def uploads_root
    Rails.root.join("storage/uploads")
  end

  def transition_status!(from:, to:)
    unless status == from
      raise InvalidTransition, "#{from} 상태에서만 전환할 수 있습니다 (현재: #{status})"
    end

    update!(status: to)
  end

  # 32hex 비추측성 토큰 — 공개 업로드 URL의 유일한 방어선(SEC-001 예외 경로).
  def assign_image_token
    self.image_token ||= SecureRandom.hex(16)
  end
end
