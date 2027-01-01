# frozen_string_literal: true

# 게시글 발행 서비스(F10 — PUB-001~006). 승인된 초안을 Instagram 캐러셀 3단계로 발행한다.
#   (1) 사진마다 자식 컨테이너 생성 → (2) 단일이면 바로, 2장 이상이면 캐러셀 컨테이너 →
#   (3) media_status FINISHED 폴링 → (4) media_publish 성공 응답(id)을 받은 직후에만
#   mark_published!로 발행 완료 표시(PUB-002 — RPL-007 준용).
# 외부 API 호출은 이 서비스(PublishPostDraftJob 경유)에서만 한다. 잡 재시도는 두지 않고
# 실패 사유를 기록해 운영자가 [다시 발행]으로 재시도한다(PUB-004).
class PostDrafts::PublishService
  # 상태 폴링 간격·상한 — 최대 2분(FINISHED가 없으면 일시 오류로 본다).
  POLL_INTERVAL_SECONDS = 5
  POLL_MAX_ATTEMPTS = 24
  # PUB-006 — 24시간 발행 한도.
  PUBLISH_LIMIT_PER_24H = 50

  Result = Struct.new(:ok, :message) do
    def ok? = ok
  end

  def initialize(draft:)
    @draft = draft
  end

  def call
    # PUB-001·PUB-007 — 승인 초안 또는 예약 시각이 지난 scheduled 초안만 발행한다.
    # scheduled이 아직 미래면 상태를 바꾸지 않고 거절한다(예약 스캔 잡 이중 방어).
    unless %w[approved scheduled].include?(@draft.status)
      return Result.new(false, "승인된 초안만 발행할 수 있습니다")
    end
    if @draft.status == "scheduled" && !@draft.publish_due?
      return Result.new(false, "아직 예약 시각이 되지 않았습니다")
    end

    guard_failure("temporary", "사진이 1장 이상 필요합니다") unless images_valid?
    guard_failure("rate_limit", "발행 한도(50건/24시간)를 채웠습니다") if rate_limited?
    guard_failure("temporary", "인스타그램 연결을 확인해 주세요") unless connection_active?

    # C1 — CAS 경합 방어: 패배하면 사유 기록 없이 즉시 거절한다(다른 잡이 이미 발행 중).
    return Result.new(false, "이미 발행이 진행 중입니다") unless claim_publishing

    publish
  rescue GuardedFailure => e
    # 사유는 guard_failure에서 이미 fail!로 기록했다.
    Result.new(false, e.message)
  rescue Instagram::PublishPermissionError => e
    fail_with_result("permission", "인스타 발행 권한이 없습니다 — Meta 앱에 instagram_business_content_publish 권한이 필요합니다", e)
  rescue Instagram::PublishRateLimitError => e
    fail_with_result("rate_limit", "발행 한도를 초과했습니다 — 24시간 뒤에 다시 시도해 주세요", e)
  rescue TransientPublishError => e
    fail_with_result("temporary", e.message, e)
  rescue Instagram::TransientError, StandardError => e
    fail_with_result("temporary", "일시 오류로 발행하지 못했습니다 — 잠시 뒤 [다시 발행]으로 시도해 주세요", e)
  end

  private

  # TOCTOU 방어(SendRepliesJob의 update_all CAS 패턴 준용) — approved·scheduled에서
  # publishing으로의 전환을 한 문으로 원자적으로 처리한다. 더블클릭으로 잡이 2개 큐잉돼도
  # 한쪽만 통과한다. scheduled 행은 예약 시각이 지났다는 조건을 CAS에 포함해 이중 확인한다.
  # 사유를 기록하지 않는다 — 경합 패배는 실패가 아니라 '다른 잡이 이미 발행 중'이다.
  def claim_publishing
    scope = PostDraft.where(id: @draft.id, status: %w[approved scheduled])
    scope = scope.where(scheduled_at: ..Time.current) if @draft.status == "scheduled"
    changed = scope.update_all(status: "publishing", scheduled_at: nil, updated_at: Time.current)
    @draft.reload if changed == 1 # 메모리 동기 — 수동 대입은 dirty가 지워져 fail!이 status를 못 쓴다
    changed == 1
  end

  def images_valid?
    @draft.images_count.between?(1, PostDraft::MAX_IMAGES)
  end

  def rate_limited?
    PostDraft.where(status: "published").where(published_at: 24.hours.ago..).count >= PUBLISH_LIMIT_PER_24H
  end

  # ACC-005 — 연결이 끊긴 상태에서는 발행하지 않는다. 봇 정지 결선은
  # InstagramConnection#recompute_status! 한 곳이 담당하므로 여기서 stop! 하지 않는다.
  def connection_active?
    connection = InstagramConnection.current
    connection.present? && connection.computed_status == "active"
  end

  def connection
    InstagramConnection.current
  end

  # 상태를 바꾸기 전 가드에서 걸리면 fail!로 사유만 기록한다(fail!은 publishing이
  # 아니면 상태를 바꾸지 않는다) — 승인 상태가 유지되어 곧바로 다시 시도할 수 있다.
  def guard_failure(kind, message)
    @draft.fail!(kind, message)
    raise GuardedFailure, message
  end

  def publish
    client = Instagram::Client.new(access_token: connection.access_token)
    account_id = connection.instagram_account_id

    creation_id = build_creation(client: client, account_id: account_id)
    wait_until_finished(client: client, creation_id: creation_id)
    published_id = client.media_publish(account_id: account_id, creation_id: creation_id)
    raise TransientPublishError, "인스타가 발행 id를 돌려주지 않았습니다" if published_id.blank? # W2

    @draft.mark_published!
    Result.new(true, "발행을 완료했습니다")
  end

  # 자식 컨테이너 → 캐러셀 컨테이너(단일 사진이면 자식 컨테이너가 곧 발행 대상).
  # 캡션은 단일 사진이면 자식 컨테이너에, 캐러셀이면 캐러셀 컨테이너에 한 번 실린다(B1).
  def build_creation(client:, account_id:)
    children = (1..@draft.images_count).map do |n|
      container_id = client.media_container(
        account_id: account_id,
        image_url: @draft.image_url(n),
        is_carousel_item: true,
        caption: (@draft.caption.to_s if @draft.images_count == 1)
      )
      raise TransientPublishError, "인스타가 컨테이너 id를 돌려주지 않았습니다" if container_id.blank? # W2

      container_id
    end

    if children.size == 1
      children.first
    else
      carousel_id = client.carousel_container(account_id: account_id, children: children,
                                              caption: @draft.caption.to_s)
      raise TransientPublishError, "인스타가 컨테이너 id를 돌려주지 않았습니다" if carousel_id.blank? # W2

      carousel_id
    end
  end

  def wait_until_finished(client:, creation_id:)
    POLL_MAX_ATTEMPTS.times do
      case client.media_status(creation_id: creation_id)
      when "FINISHED" then return
      when "ERROR"
        raise TransientPublishError,
              "인스타가 사진을 처리하지 못했습니다(비율·용량 확인)"
      end
      sleep(POLL_INTERVAL_SECONDS)
    end
    raise TransientPublishError, "인스타가 사진 처리를 완료하지 않았습니다"
  end

  # 폴링 단계의 실패는 Instagram 오류 계층이 아니라 발행 흐름 자체의 일시 실패다.
  class TransientPublishError < StandardError; end

  # 상태를 바꾸기 전 가드 실패 — publish 블록에 들어가지 못하게 하는 내부 신호.
  class GuardedFailure < StandardError; end

  def fail_with_result(kind, message, error)
    Rails.logger.warn(
      "[PublishService] draft=#{@draft.id} failure_kind=#{kind} " \
      "error=#{error.class.name} — 사유만 기록(본문·토큰 미출력)" # SEC-004
    )
    @draft.fail!(kind, message)
    Result.new(false, message)
  end
end
