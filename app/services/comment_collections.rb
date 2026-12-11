# frozen_string_literal: true

# 댓글 수집 도메인 네임스페이스 — F4. 상수·공용 구조체·오류 공동 대응을 두고,
# 주기 서비스(SyncPostsService·ScanPostService·SyncRecentPostsService)는 하위 파일에 둔다.
module CommentCollections
  COMMENT_PAGE_SIZE = 50           # 댓글·대댓글 페이지당 건수(API 최대)
  MEDIA_PAGE_SIZE = 100            # 게시글 목록 페이지당 건수
  MAX_MEDIA_PAGES = 3              # 게시글 목록 최대 페이지 수(PRD 10.1.1 — since 경계 여유 포함)
  MAX_PAGES_PER_POST = 5           # 게시글·조회 1회당 최상위 댓글 페이지 상한(COL-006)
  MAX_COMMENT_PAGES_PER_CYCLE = 50 # 주기당 댓글 조회 합계 상한(COL-006)
  MAX_REPLY_PAGES_PER_COMMENT = 5  # 대댓글 이어 보기 — 댓글당 상한
  MAX_REPLY_PAGES_PER_SCAN = 10    # 대댓글 이어 보기 — 게시글·조회 1회당 상한
  WINDOW_MARGIN = 1.day            # 게시글 목록 since의 경계 여유(PRD 10.1.1 — 포함 여부 미확인)

  # 게시글과 이번 목록에서 얻은 API 댓글 수(대댓글 포함)의 쌍 — 변경 감지(COL-007) 기준값.
  PostEntry = Struct.new(:post, :api_comments_count, keyword_init: true)

  # 호출 한도 초과로 주기를 멈춤(COL-004) — 상태 기록 뒤 던진다.
  class Paused < StandardError; end

  # 토큰 무효·권한 부족·계정 유형·계정 제한(ACC-005·RPL-010) — 연결 기록 뒤 던진다.
  class ConnectionBroken < StandardError; end

  module_function

  # 주기 전체를 멈춰야 하는 인스타그램 오류인가(한도 초과·토큰 무효·권한 부족·계정 유형·계정 제한).
  def cycle_wide_error?(error)
    case error
    when Instagram::RateLimitError,
         Instagram::InvalidTokenError,
         Instagram::PermissionDeniedError, # 하위인 AccountTypeError 포함(ACC-001)
         Instagram::AccountRestrictedError
      true
    else
      false
    end
  end

  # 인스타그램 오류 공동 대응. 서비스는 rescue한 오류를 cycle_wide_error?로 걸러 이 메서드에 넘긴다.
  # 이후 Paused·ConnectionBroken이 던져지면 주기 전체가 멈춘다.
  def handle_instagram_error(error, connection:, state:)
    case error
    when Instagram::RateLimitError
      # 호출 한도 초과 — 복구 시각까지 멈춘다(COL-004).
      state.pause_for_rate_limit!(regain_access_in: error.regain_access_in)
      raise Paused
    when Instagram::InvalidTokenError,
         Instagram::PermissionDeniedError,
         Instagram::AccountRestrictedError
      # 토큰 무효·권한 부족·계정 유형·계정 제한 — 봇 자동 정지(ACC-005·RPL-010).
      # 단, 주기 시작 뒤 토큰이 교체됐으면 이 오류는 옛 토큰의 것이므로 기록하지 않는다(ACC-007).
      latest = InstagramConnection.find_by(id: connection.id)
      if latest.nil? || latest.token_issued_at != connection.token_issued_at
        raise ConnectionBroken
      end

      latest.mark_broken!(code: error.code || error.class.name, message: error.message)
      raise ConnectionBroken
    else
      raise error
    end
  end
end
