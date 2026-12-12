# frozen_string_literal: true

# 답글 1건 발송 — ① 재시도 행의 자기 게시 확인(RPL-008, target_gone 오답보다 먼저)
# ② 발송 직전 확인(RPL-004) ③ 발송 가드 재검사(GEN-006·RPL-002) ④ 등록 → 성공 확인 후 기록(RPL-007).
# connection은 기본 nil — 호출부가 넘기지 않으면 답글마다 현재 연결을 다시 읽어
# 배치 중 토큰 교체(ACC-007)를 자연 흡수한다(W1).
# 실패는 10.1.1 분류표로 마감하고, 일시 오류만 posting을 유지해 잡이 재시도한다(RPL-009).
class ReplyDeliveries::DeliverReplyService
  # URL 포함 답글 발송 금지(GEN-006) — F5 생성 가드와 같은 패턴의 발송 도메인 상수.
  URL_PATTERN = %r{(https?://|www\.)}i

  # 재시도 전 게시 확인(RPL-008)에서 시각 비교 시 허용할 오차 — 인스타 시각과의 차이를 흡수한다.
  POSTED_DETECT_GRACE = 5.minutes

  # retry_attempt — 재시도 실행 여부. 시각 기반 게시 감지(R-5)는 이전 시도가 있을 때만 켠다.
  def initialize(reply:, connection: nil, setting: BotSetting.current, client: nil,
                 now: Time.current, retry_attempt: false)
    @reply = reply
    @connection = connection
    @setting = setting
    @client = client
    @now = now
    @retry_attempt = retry_attempt
  end

  def call
    # 잡이 원자적으로 posting으로 넘긴 행만 발송한다 — pending은 여기서 건드리지 않는다.
    return skipped("발송 대상 상태가 아닙니다") unless reply.status == "posting"

    # ACC-005 이중 방어 — 끊긴 연결로는 호출하지 않는다.
    if resolve_connection.computed_status == "error"
      reply.mark_failed!(kind: "auth", message: "연결 오류 — 발송 보류", at: now)
      return failed("연결 오류 — 발송 보류")
    end

    verify_target_result = verify_target!
    return verify_target_result if verify_target_result

    guard_result = enforce_send_guards!
    return guard_result if guard_result

    deliver!
  rescue StandardError => error
    handle_failure(error)
  end

  # RPL-008 게시 확인 전용 — 잡이 temporary 행과 시도 소진 마감 앞에서 쓴다.
  # 자기 답글이 이미 게시됐으면 posted로 마감하고(봇 답글 행 포함) 답글 id를 돌려준다.
  # 이 경로는 실제 시도가 있었던 행만 오므로 시각 기반 감지를 켠다.
  # 못 찾거나 확인이 실패하면 nil — 재시도·마감 흐름을 유지한다.
  def confirm_posted!
    data = instagram_client.comment(comment_id: reply.instagram_comment.instagram_comment_id)
    mark_posted_from!(data, time_based: true)
  rescue StandardError
    nil
  end

  private

  attr_reader :reply, :setting, :client, :now, :retry_attempt

  # W1 — 주입이 없으면 그 시점의 현재 연결을 쓴다(잡은 매 답글마다 새 서비스를 만든다).
  def resolve_connection
    @connection || InstagramConnection.current
  end

  # RPL-004 — 대상 댓글이 존재하고·숨겨지지 않았고·계정주인이 아직 답하지 않았는지 확인한다.
  # 위반이면 재시도 없이 실패로 마감하고 발송하지 않는다.
  def verify_target!
    data = instagram_client.comment(comment_id: reply.instagram_comment.instagram_comment_id)

    # C1 — 재시도(retry) 행의 자기 게시를 '계정주인이 이미 답변' target_gone으로 오답 마감하지 않게
    # 게시 확인(detect_posted_reply_id)을 target 검사보다 먼저 돌린다(RPL-008·LRN-002).
    if mark_posted_from!(data, time_based: retry_attempt)
      return ReplyDeliveries::Result.new(state: :ok, reply: reply, message: "재시도 전 게시 확인 — 이미 게시됨")
    end

    if data["hidden"].present?
      reply.mark_failed!(kind: "target_gone", message: "대상 댓글이 숨겨져 있어 발송하지 않았습니다", at: now)
      return failed("대상 댓글 숨김")
    end
    if owner_replied?(data)
      reply.mark_failed!(kind: "target_gone", message: "계정주인이 이미 답변했습니다", at: now)
      return failed("계정주인 답변 이미 존재")
    end
    nil
  rescue StandardError => error
    kind = Instagram.reply_failure_kind(error)
    if kind == "temporary"
      return temporary("발송 직전 확인 실패 — 일시 오류")   # posting 유지 — 잡이 재시도한다
    end
    if kind == "auth"
      # R-3 — target 검사 중 토큰 무효도 handle_failure의 auth 결선과 맞춘다(ACC-005).
      reply.mark_failed!(kind: kind, message: "발송 직전 확인 실패: #{error.message}", at: now)
      resolve_connection.mark_broken!(code: (error.code if error.respond_to?(:code)), message: error.message)
      return stopped("연결 오류 — 재연결이 필요합니다")
    end
    reply.mark_failed!(kind: kind, message: "발송 직전 확인 실패: #{error.message}", at: now)
    failed("발송 직전 확인 실패")
  end

  # B1 — create_reply 직전 가드 재검사(GEN-006 URL·RPL-002 최대 길이).
  # 생성 가드 재시도 창이나 무검증 수정으로 들어온 위반 문구는 발송하지 않고 hold로 마감한다.
  def enforce_send_guards!
    if reply.text.match?(URL_PATTERN)
      reply.mark_hold!(reason: "가드: URL 포함 — 발송 직전 재검사", at: now)
      skipped("가드: URL 포함")
    elsif reply.text.length > setting.reply_max_length
      reply.mark_hold!(reason: "가드: 최대 길이 초과(#{setting.reply_max_length}자) — 발송 직전 재검사", at: now)
      skipped("가드: 최대 길이 초과")
    end
  end

  def deliver!
    posted_reply_id = instagram_client.create_reply(
      comment_id: reply.instagram_comment.instagram_comment_id,
      message: reply.text
    )
    # M1 — 빈 id는 성공 확정이 아니다. posting을 유지해 잡이 재시도하게 한다.
    return temporary("발송 응답에 답글 id가 없습니다 — 재시도") if posted_reply_id.blank?

    # RPL-007 — 성공 응답의 답글 id를 확인한 뒤에만 posted로 기록한다.
    reply.mark_posted!(instagram_reply_id: posted_reply_id, posted_at: now)
    absorb_bot_comment_failure { record_bot_comment!(posted_reply_id) }   # W2 — 게시 성공은 유지
    ReplyDeliveries::Result.new(state: :ok, reply: reply)
  end

  # 게시된 자기 답글을 찾아 posted로 마감하고 답글 id를 돌려준다(RPL-008).
  # 판정: 응답 id와 instagram_reply_id 일치(직접 근거 — 항상 인정), 또는 시각 기반(이전 시도가 있을 때만 —
  # R-5: 첫 시도에서는 클레임 직전의 운영자 수동 답변을 봇 게시로 오인할 수 있어 비활성).
  def mark_posted_from!(data, time_based: false)
    posted_reply_id = detect_posted_reply_id(data, time_based: time_based)
    return nil unless posted_reply_id

    reply.mark_posted!(instagram_reply_id: posted_reply_id, posted_at: now)
    absorb_bot_comment_failure { record_bot_comment!(posted_reply_id) }
    posted_reply_id
  end

  def detect_posted_reply_id(data, time_based:)
    since = reply.updated_at - POSTED_DETECT_GRACE
    Array(data["replies"]).each do |posted|
      return posted["id"] if reply.instagram_reply_id.present? &&
                             posted["id"].to_s == reply.instagram_reply_id.to_s
      next unless time_based

      posted_at = parse_time(posted["timestamp"])
      next if posted_at.nil? || posted_at < since
      return posted["id"] if owner_from?(posted)
    end
    nil
  end

  # 발송에 쓴 봇 답글을 댓글 행으로 남긴다 — 수집이 author_kind을 덮지 않는다(LRN-002).
  # 유니크 인덱스 경합은 find-or-create + RecordNotUnique rescue로 방어한다(COL-002와 같은 패턴).
  def record_bot_comment!(posted_reply_id)
    target = reply.instagram_comment
    InstagramComment.find_or_create_by!(instagram_comment_id: posted_reply_id) do |comment|
      comment.instagram_post_id = target.instagram_post_id
      comment.parent_id = target.id
      comment.author_kind = "bot"
      comment.text = reply.text
      comment.commented_at = now
      comment.collected_with_bot_on = true
    end
  rescue ActiveRecord::RecordNotUnique
    InstagramComment.find_by!(instagram_comment_id: posted_reply_id)
  end

  # W2 — 게시(성공 응답 확인)는 이미 끝났다. 봇 행 저장 실패로 posted를 failed로 되돌리지 않고
  # 사유만 기록한다(posted→failed는 8.4·11.3 전이 밖).
  def absorb_bot_comment_failure
    yield
  rescue StandardError => error
    Rails.error.report(error, handled: true, severity: :warning,
                       context: { instagram_reply_id: reply.id, stage: "record_bot_comment" })
  end

  # 10.1.1 분류표 — 계정 제한은 재시도 없이 봇 자동 정지(RPL-010), 토큰 무효는 연결 끊김 기록(ACC-005),
  # 일시 오류만 posting을 유지해 잡이 재시도한다(RPL-009 — 재시도 상한은 잡이 관리).
  def handle_failure(error)
    kind = Instagram.reply_failure_kind(error)
    message = error.respond_to?(:message) ? error.message : error.to_s
    case kind
    when "temporary"
      temporary("일시 오류 — 재시도 대기")
    when "account_restricted"
      reply.mark_failed!(kind: kind, message: message, at: now)
      setting.stop!   # RPL-010 — 발송 도메인 전용 결선(봇 자동 정지)
      stopped("계정 제한 — 봇을 자동 정지했습니다")
    when "auth"
      reply.mark_failed!(kind: kind, message: message, at: now)
      resolve_connection.mark_broken!(code: (error.code if error.respond_to?(:code)), message: message)
      stopped("연결 오류 — 재연결이 필요합니다")   # mark_broken!이 봇도 정지시킨다(ACC-005)
    else   # target_gone · unknown
      reply.mark_failed!(kind: kind, message: message, at: now)
      failed("발송 실패")
    end
  end

  # 응답의 replies에 계정주인(연결 username — 대소문자·@ 무시, 계정 id 일치 포함)이 답변했는지 확인한다.
  def owner_replied?(data)
    Array(data["replies"]).any? { |posted| owner_from?(posted) }
  end

  def owner_from?(posted)
    connection = resolve_connection
    owner = connection.username.to_s.delete_prefix("@").downcase
    from = posted["from"] || {}
    from["username"].to_s.delete_prefix("@").downcase == owner ||
      from["id"].to_s == connection.instagram_account_id.to_s
  end

  def parse_time(value)
    Time.zone.parse(value.to_s) || Time.iso8601(value.to_s)
  rescue ArgumentError, TypeError
    nil
  end

  def instagram_client
    @client ||= Instagram::Client.new(access_token: resolve_connection.access_token)
  end

  def skipped(message)
    ReplyDeliveries::Result.new(state: :skipped, reply: reply, message: message)
  end

  def temporary(message)
    ReplyDeliveries::Result.new(state: :temporary, reply: reply, message: message)
  end

  def failed(message)
    ReplyDeliveries::Result.new(state: :failed, reply: reply, message: message)
  end

  # C2 — 봇 자동 정지로 이어지는 실패(auth·account_restricted). 잡이 이 결과를 받으면
  # 같은 배치의 남은 발송을 즉시 멈춘다(RPL-010 — 정지 선언 뒤 발송 지속 금지).
  def stopped(message)
    ReplyDeliveries::Result.new(state: :stopped, reply: reply, message: message)
  end
end
