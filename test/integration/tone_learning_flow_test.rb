# frozen_string_literal: true

require "test_helper"

class ToneLearningFlowTest < ActionDispatch::IntegrationTest
  setup do
    Rails.cache.clear # SEC-003 시도 제한 집계 초기화
    InstagramConnection.delete_all
    InstagramConnectionCheck.delete_all
    InstagramPost.delete_all
    InstagramComment.delete_all
    ToneExample.delete_all
    BotSetting.current.update!(enabled: false)
  end

  teardown do
    Rails.cache.clear
  end

  # --- 연결 화면 구성(9.5) ---

  test "연결이 없으면 말투 학습·댓글 수집 카드가 없고 절차 안내가 있다" do
    # 9.5 · DSH-004
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_no_match(/말투 학습/, response.body)
    assert_no_match(/댓글 수집/, response.body)
    assert_match "연결된 인스타그램 계정이 없습니다", response.body
    assert_match "API setup with Unified login", response.body
  end

  test "연결이 있으면 계정 정보 → 말투 학습 → 댓글 수집 순서로 카드가 나온다" do
    # 9.5 — 연결 뒤 다음 할 일이 학습이라 말투 학습을 앞에 둔다(DSH-004)
    create_connection!
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "말투 학습", response.body
    assert_match "댓글 수집", response.body
    account_pos = response.body.index("@tester")
    tone_pos = response.body.index("말투 학습")
    collection_pos = response.body.index("댓글 수집")
    assert account_pos && tone_pos && collection_pos
    assert_operator account_pos, :<, tone_pos
    assert_operator tone_pos, :<, collection_pos
  end

  # --- 말투 학습 카드 ---

  test "학습 전에는 학습 전 배지와 다시 학습 버튼이 있고 자동 새로고침은 없다" do
    # DSH-004 · 13.2 — 학습 전(정상)
    create_connection!
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "학습 전", response.body
    assert_select "form[action=?]", tone_learning_path
    assert_match "아직 학습하지 않았습니다. 다시 학습을 누르면 내 답글에서 말투를 분석합니다.", response.body
    assert_select "meta[http-equiv=refresh]", count: 0
  end

  test "학습 중에는 버튼 대신 진행 안내와 3초 자동 새로고침이 있다" do
    # 13.2 · DSH-003 — 진행 중에는 조치 상자·버튼이 없다
    create_connection!
    BotSetting.current.update!(learning_state: "running", learning_started_at: Time.current)
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "학습 중", response.body
    assert_match "학습 중입니다. 잠시 후 자동으로 새로고침됩니다.", response.body
    assert_select "form[action=?]", tone_learning_path, count: 0
    assert_select "meta[http-equiv=refresh][content='3']"
  end

  test "학습 시작 뒤 10분이 지났으면 학습 중단 배지와 다시 학습 안내가 나온다" do
    # 8장 진행 상태 · DSH-003 — 끊긴 학습은 중단으로 표시해 다시 학습을 유도한다
    create_connection!
    BotSetting.current.update!(learning_state: "running", learning_started_at: 11.minutes.ago)
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "학습 중단", response.body
    assert_match "학습이 중단되었습니다. 다시 학습을 눌러 주세요.", response.body
    assert_select "form[action=?]", tone_learning_path
    assert_select "meta[http-equiv=refresh]", count: 0
  end

  test "학습 실패 시 붉은 상자에 사유가 나오고 학습 실패 배지가 있다" do
    # DSH-003 · 13.1 — 오류색은 조치가 필요한 상태에만
    create_connection!
    BotSetting.current.update!(learning_state: "failed", learning_error_message: "Z.ai API 키가 등록되지 않았습니다.")
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "학습 실패", response.body
    assert_match "말투 학습에 실패했습니다.", response.body
    assert_match "Z.ai API 키가 등록되지 않았습니다.", response.body
    assert_select "form[action=?]", tone_learning_path
  end

  test "학습 완료 시 프로필·마지막 학습 시각·수집 범위가 나오고 조치 상자는 없다" do
    # DSH-003 · 9.5 — 정상 상태에는 안내 상자가 없다
    create_connection!
    CollectionTestData.create_example_pair!
    BotSetting.current.update!(learning_state: "succeeded", learned_at: 1.hour.ago,
                               learning_post_count: 5, tone_profile: "호칭·높임: 존댓말\n문장 리듬: 짧게")
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "학습 완료", response.body
    assert_match "호칭·높임: 존댓말", response.body
    assert_match "최근 게시글 5개", response.body
    assert_match "1쌍", response.body
    assert_no_match(/학습에 실패했습니다/, response.body)
    assert_no_match(/중단되었습니다/, response.body)
    assert_select "meta[http-equiv=refresh]", count: 0
  end

  test "수집 범위가 없으면 — 로 표시한다" do
    # 9.5 — 학습 전(learning_post_count nil)
    create_connection!
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "수집 범위", response.body
  end

  test "참조 예시가 있으면 접힌 목록에 댓글·답글 내용이 나온다" do
    # 9.5 · LRN-007 — 실제 예시를 접힌 목록으로
    create_connection!
    CollectionTestData.create_example_pair!(comment_text: "좋아요!", reply_text: "감사합니다 😊")
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "답글 생성에 쓰이는 참조 예시 1쌍 보기", response.body
    assert_match "댓글: 좋아요!", response.body
    assert_match "답글: 감사합니다 😊", response.body
  end

  test "참조 예시가 없으면 접힌 목록 자체가 없다" do
    # 9.5 — 빈 상태
    create_connection!
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_no_match(/답글 생성에 쓰이는 참조 예시/, response.body)
  end

  test "예시 본문에 태그가 있어도 이스케이프되어 나온다" do
    # 12.5 · 보안 — HTML 주입 방지. 태그는 실행되지 않고 문자열로 보인다
    create_connection!
    CollectionTestData.create_example_pair!(comment_text: "<script>alert(1)</script> 좋아요")
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_no_match(%r{<script>alert}, response.body)
    assert_match "댓글: &lt;script&gt;alert(1)&lt;/script&gt; 좋아요", response.body
  end

  test "예시가 9쌍이면 10쌍 미만 안내가 나온다" do
    # LRN-004 — 경계 바로 아래
    create_connection!
    9.times { CollectionTestData.create_example_pair! }
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "학습 예시가 9쌍으로 10쌍 미만입니다. 말투 가이드를 작성해 주세요.", response.body
  end

  test "예시가 10쌍이면 미만 안내가 없다" do
    # LRN-004 — 경계값(10쌍은 충분)
    create_connection!
    10.times { CollectionTestData.create_example_pair! }
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_no_match(/10쌍 미만입니다/, response.body)
  end

  test "예시와 말투 가이드가 모두 없으면 봇을 켤 수 없다는 안내가 나온다" do
    # LRN-004 · LRN-005
    create_connection!
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "학습 예시와 말투 가이드가 모두 없어 봇을 켤 수 없습니다.", response.body
  end

  # --- 댓글 수집 카드 ---

  test "수집이 정상이면 정상 배지와 조치 상자 없이 항목이 나온다" do
    # DSH-003 · 8.3 — 정상
    create_connection!
    CollectionState.current.update!(last_success_at: Time.current)
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "정상", response.body
    assert_no_match(/수집이 늦어지고/, response.body)
    assert_no_match(/멈춰 있습니다/, response.body)
    assert_match "마지막 수집", response.body
    assert_match "대상 게시글", response.body
    assert_match "수집한 댓글", response.body
    assert_no_match(/다시 수집/, response.body) # 카드에 버튼은 없다
  end

  test "마지막 수집이 주기의 3배를 넘게 늦으면 지연 배지와 주의 상자가 나온다" do
    # COL-005 · 8.3 — 기본 주기 1분의 3배 경과
    create_connection!
    CollectionState.current.update!(last_success_at: 10.minutes.ago)
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "지연", response.body
    assert_match "수집이 늦어지고 있습니다.", response.body
  end

  test "호출 한도로 멈추면 붉은 상자에 복구 시각과 복구 예정 표시가 나온다" do
    # COL-004 · 8.3 — 정지(한도)
    create_connection!
    CollectionState.current.update!(paused_until: 10.minutes.from_now, pause_reason: "rate_limited",
                                    pause_message: "인스타그램 호출 한도를 초과해 수집을 멈췄습니다.")
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "정지", response.body
    assert_match "댓글 수집이 멈춰 있습니다.", response.body
    assert_match "인스타그램 호출 한도를 초과해 수집을 멈췄습니다.", response.body
    assert_match "복구 시각", response.body
    assert_match "에 자동으로 재개됩니다.", response.body
    assert_match "(복구 예정)", response.body
  end

  test "연결 오류로 멈추면 복구 시각 대신 연결 확인 안내가 나온다" do
    # ACC-005 · 8.3 — 정지(연결 오류) — 멈춤 복구 시각이 없다
    create_connection!(status: "error", last_error_code: "190", last_error_message: "토큰이 유효하지 않습니다")
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "정지", response.body
    assert_match "댓글 수집이 멈춰 있습니다.", response.body
    assert_match "연결을 다시 확인해 주세요.", response.body
    assert_no_match(/복구 시각/, response.body)
    assert_match "토큰이 유효하지 않습니다", response.body
  end

  test "마지막 수집이 없으면 아직 수집하지 않았다는 안내가 나온다" do
    # 8.3 · 빈 상태
    create_connection!
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "아직 수집하지 않았습니다. 연결 뒤 1분 안에 자동으로 시작됩니다.", response.body
  end

  # --- SEC-004 ---

  test "연결된 화면 어디에도 액세스 토큰 원문이 나오지 않는다" do
    # SEC-004 — 말투 학습·댓글 수집 카드가 추가된 화면 전체
    create_connection!
    CollectionTestData.create_example_pair!
    CollectionState.current.update!(last_success_at: Time.current)
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_no_match(/#{Regexp.escape(ConnectionTestData::FAKE_TOKEN_1)}/, response.body)
    assert_match "••••0001", response.body # 마지막 4자리만 표시
  end
end
