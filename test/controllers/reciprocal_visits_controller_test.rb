# frozen_string_literal: true

require "test_helper"

# 답방 도우미 컨트롤러(9.6) — 인증·목록 렌더링·완료 표시(upsert)·해제·빈 username 방어를 검증한다.
# 외부 API 호출이 전혀 없다(PRD 12.6).
class ReciprocalVisitsControllerTest < ActionDispatch::IntegrationTest
  include CollectionTestData

  setup do
    Rails.cache.clear # SEC-003 시도 제한 집계 초기화 — log_in_as도 create 액션을 거친다
    @post = create_post!
  end

  teardown do
    Rails.cache.clear
  end

  # --- 접근 제어(SEC-001) ---

  test "비로그인 GET은 로그인 화면으로 보낸다(SEC-001)" do
    get reciprocal_visits_path
    assert_redirected_to login_path
  end

  test "비로그인 완료 표시 POST도 로그인 화면으로 보낸다(SEC-001)" do
    post reciprocal_visits_path, params: { username: "foodie1" }
    assert_redirected_to login_path
    assert_equal 0, ReciprocalVisit.count
  end

  # --- 목록 ---

  test "index는 200으로 목록을 렌더링한다" do
    log_in_as
    create_comment!(post: @post, username: "foodie1", created_at: 1.hour.ago)

    get reciprocal_visits_path
    assert_response :success
    assert_match "foodie1", response.body
    assert_match "답방", response.body
    # flex 항목인 button_to form의 수축 금지(form_class shrink-0)와 버튼 한 줄 유지(whitespace-nowrap) —
    # 미적용 시 버튼이 글자 폭까지 수축해 세로 줄바꿈(운영 실측 결함)
    assert_match "shrink-0", response.body
    assert_match "whitespace-nowrap", response.body
  end

  test "댓글 2건 이상 계정은 이전 댓글들 보기 드롭다운을 렌더링한다" do
    log_in_as
    post = create_post!(caption: "고기파티 🥩")
    create_comment!(post: post, username: "foodie1", created_at: 2.hours.ago)
    create_comment!(post: post, username: "foodie1", created_at: 1.hour.ago)

    get reciprocal_visits_path
    assert_response :success
    assert_match "이전 댓글들 보기(총 2건)", response.body
    # 날짜 span 수축 방어(whitespace-nowrap shrink-0)와 캡션 truncate 활성(min-w-0) —
    # 미적용 시 수축분이 날짜에 몰려 세로 줄바꿈(운영 스크린샷 실측 결함)
    assert_match "shrink-0 whitespace-nowrap", response.body
    assert_match "min-w-0 truncate", response.body
  end

  test "댓글 1건 계정만 있으면 이전 댓글들 보기는 렌더링하지 않는다" do
    log_in_as
    create_comment!(post: @post, username: "foodie1", created_at: 1.hour.ago)

    get reciprocal_visits_path
    assert_response :success
    assert_no_match "이전 댓글들 보기", response.body
  end

  test "30일 내 댓글이 없으면 빈 화면 문구를 보여준다" do
    log_in_as
    get reciprocal_visits_path
    assert_response :success
    assert_match "최근 30일에 댓글을 단 계정이 없습니다", response.body
  end

  # --- 완료 표시·해제 ---

  test "create는 완료 기록을 만들고 목록으로 돌아간다(303)" do
    log_in_as
    post reciprocal_visits_path, params: { username: "foodie1" }

    assert_redirected_to reciprocal_visits_path
    assert_equal 303, response.status
    assert_equal "foodie1", ReciprocalVisit.sole.username
    assert_equal "답방을 완료로 표시했습니다.", flash[:notice]
  end

  test "create 재호출은 같은 행의 완료 시각만 갱신한다(upsert — 본문 파라미터)" do
    log_in_as
    post reciprocal_visits_path, params: { username: "foodie1" }
    travel 1.hour
    post reciprocal_visits_path, params: { username: "foodie1" }

    assert_equal 1, ReciprocalVisit.count
    assert_in_delta Time.current.to_i, ReciprocalVisit.sole.reciprocated_at.to_i, 1
  end

  test "undo는 완료 기록을 해제하고 없는 계정도 조용히 통과한다(멱등)" do
    log_in_as
    ReciprocalVisit.mark_done!("foodie1")
    post undo_reciprocal_visits_path, params: { username: "foodie1" }

    assert_redirected_to reciprocal_visits_path
    assert_equal "답방 완료를 해제했습니다.", flash[:notice]
    assert_equal 0, ReciprocalVisit.count

    post undo_reciprocal_visits_path, params: { username: "foodie1" }
    assert_redirected_to reciprocal_visits_path
  end

  test "username에 @ 접두사·공백이 있어도 정규화해 처리한다" do
    log_in_as
    post reciprocal_visits_path, params: { username: " @foodie1 " }

    assert_equal "foodie1", ReciprocalVisit.sole.username
  end

  test "username이 빈 값이면 기록을 만들지 않고 안내로 돌아간다" do
    log_in_as
    post reciprocal_visits_path, params: { username: "   " }

    assert_redirected_to reciprocal_visits_path
    assert_equal 0, ReciprocalVisit.count
    assert flash[:alert].present?
  end

  test "아이디에 닷(.)이 있어도 본문 파라미터라 온전히 저장된다(세그먼트 format 문제 회피)" do
    log_in_as
    post reciprocal_visits_path, params: { username: "food.image" }

    assert_equal "food.image", ReciprocalVisit.sole.username
  end
end
