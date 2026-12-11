# frozen_string_literal: true

# 수집 주기 1회 — 시작 가드 → 게시글 목록 동기화 → 조회 대상 선정 → 상태 기록(PRD F4 구현 방식).
# 봇이 꺼져 있어도 수집한다(COL-001 — 시작 가드에서 봇 켜짐을 보지 않는다).
class CommentCollections::RunCycleService
  Result = Struct.new(:outcome, :reason, :scanned_posts, :failed_posts, :new_comments, :pages, :failure_pause,
                      keyword_init: true)
  # outcome: "ran"(주기 실행) / "skipped"(시작 가드에서 끝) / "failed"(주기 실패) / "paused"(한도 초과로 멈춤)
  #          / "broken"(연결 끊김)
  # reason: skipped일 때 "no_connection" / "connection_error" / "paused" / "not_due" / "locked",
  #         failed일 때 오류 코드, paused·broken일 때 "rate_limited" / "connection_error"
  # failure_pause: failed이고 true면 연속 실패로 멈춤 상태가 됐다(COL-009) — 잡이 연결 확인을 요청한다

  def initialize(connection: InstagramConnection.current, client: nil,
                 state: CollectionState.current, setting: BotSetting.current, now: Time.current)
    @connection = connection
    @client = client
    @state = state
    @setting = setting
    @now = now
    @scanned_posts = 0
    @failed_posts = 0
    @new_comments = 0
    @pages = 0
  end

  def call
    reason = start_guard
    return skipped_result(reason) if reason

    begin
      @state.record_attempt!(at: @now)
      entries = sync_posts
      record_api_usage
      scan_entries(entries)
      @state.record_success!(at: @now)
      Result.new(outcome: "ran", reason: nil, scanned_posts: @scanned_posts, failed_posts: @failed_posts,
                 new_comments: @new_comments, pages: @pages, failure_pause: false)
    rescue CommentCollections::Paused
      # 멈춤 시각·사유 기록은 ScanPostService 안에서 끝났다(COL-004).
      Result.new(outcome: "paused", reason: "rate_limited", scanned_posts: @scanned_posts,
                 failed_posts: @failed_posts, new_comments: @new_comments, pages: @pages, failure_pause: false)
    rescue CommentCollections::ConnectionBroken
      # 연결 오류 기록·봇 정지는 ScanPostService 안에서 끝났다(ACC-005·RPL-010).
      Result.new(outcome: "broken", reason: "connection_error", scanned_posts: @scanned_posts,
                 failed_posts: @failed_posts, new_comments: @new_comments, pages: @pages, failure_pause: false)
    rescue Instagram::Error => e
      fail_cycle(code: e.code.present? ? e.code.to_s : "unknown", message: e.message)
    rescue StandardError => e
      Rails.error.report(e, handled: true, severity: :error)
      fail_cycle(code: "error", message: e.class.name)
    end
  ensure
    @state.release_lock!(locked_at: @locked_at) if @locked # 내가 찍은 잠금만 놓아준다
  end

  private

  # 시작 가드 — 해당하면 인스타그램을 호출하지 않고 skipped로 끝낸다(PRD F4 구현 방식 순서).
  def start_guard
    return "no_connection" if @connection.nil?
    return "connection_error" if @connection.computed_status == "error" # ACC-005 — 오류 연결로 API를 부르지 않는다

    if @state.paused?(at: @now) # COL-004 — 복구 시각이 아직 미래라 멈춤 중
      return "paused"
    elsif @state.paused_until.present?
      @state.clear_pause! # 복구 시각이 지났으면 해제하고 진행한다
    end
    return "not_due" unless @state.due?(interval_minutes: @setting.collection_interval_minutes, at: @now)
    return "locked" unless @state.acquire_lock!(at: @now) # 다른 주기가 3분 안에 실행 중

    @locked = true
    @locked_at = @now # 내가 찍은 잠금만 놓기 위한 시각(MINOR — takeover된 잠금 보호)
    nil
  end

  # 게시글 목록 동기화(COL-003 — 목록 조회는 대상 기간 시작 1일 전부터, 서비스 안에서 자른다).
  def sync_posts
    CommentCollections::SyncPostsService.new(
      connection: @connection, client: client, state: @state,
      posted_since: @now - @setting.target_post_days.days
    ).call
  end

  def record_api_usage
    @connection.record_api_usage!(@client.last_usage)
  end

  def client
    @client ||= Instagram::Client.new(access_token: @connection.access_token)
  end

  # 조회 대상 선정과 스캔 — 목록은 최신순. 주기당 댓글 조회 합계는 50페이지(COL-006),
  # 게시글 하나의 실패는 그 게시글만 미룬다(COL-008). Paused·ConnectionBroken은 상위로 전파한다.
  def scan_entries(entries)
    entries.each do |entry|
      next unless scan_target?(entry) # COL-007 — 댓글 수가 안 바뀐 게시글은 매 주기 조회하지 않는다

      remaining = CommentCollections::MAX_COMMENT_PAGES_PER_CYCLE - @pages
      break if remaining <= 0 # 남은 게시글은 다음 주기로 미룬다(COL-006)

      result = CommentCollections::ScanPostService.new(
        client: client, connection: @connection, state: @state, now: @now
      ).call(
        post: entry.post, mode: scan_mode(entry), api_comments_count: entry.api_comments_count,
        max_pages: [ CommentCollections::MAX_PAGES_PER_POST, remaining ].min, bot_on: @setting.bot_on?
      )
      aggregate(result)
    end
  end

  # 이번 주기에 조회할 게시글인가 — 실패 재시도 가능(COL-008)이고 변경·새로고침 대상(COL-007).
  def scan_target?(entry)
    return false unless entry.post.scan_retryable?(at: @now)

    scan_mode(entry).present?
  end

  # 모드 — 댓글 수가 바뀌었으면 :change, 아니면 새로고침 시각이 됐을 때 :refresh.
  def scan_mode(entry)
    if entry.post.change_scan_due?(api_count: entry.api_comments_count)
      :change
    elsif entry.post.refresh_due?(at: @now)
      :refresh
    end
  end

  def aggregate(result)
    @pages += result.pages
    @scanned_posts += 1
    @failed_posts += 1 if result.outcome == "failed"
    @new_comments += result.new_comments
  end

  # 주기 실패 1회로 센다 — 3회 연속이면 15분 멈춤(COL-009).
  def fail_cycle(code:, message:)
    paused = @state.record_failure!(code: code, message: message, at: @now)
    Result.new(outcome: "failed", reason: code, scanned_posts: @scanned_posts, failed_posts: @failed_posts,
               new_comments: @new_comments, pages: @pages, failure_pause: paused)
  end

  def skipped_result(reason)
    Result.new(outcome: "skipped", reason: reason, scanned_posts: 0, failed_posts: 0,
               new_comments: 0, pages: 0, failure_pause: false)
  end
end
