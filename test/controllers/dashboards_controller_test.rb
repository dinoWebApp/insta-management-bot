# frozen_string_literal: true

require "test_helper"

# 대시보드 컨트롤러 — F7(PRD 9.2). 로그인(SEC-001)·지표 카드 링크(DSH-002)·처음 사용 안내(DSH-004)를 검증한다.
class DashboardsControllerTest < ActionDispatch::IntegrationTest
  include CollectionTestData
  include ActionView::Helpers::DateHelper # '다음 수집까지' 기대값 계산(COL-005)

  NOW = Time.zone.local(2026, 12, 12, 10, 0, 0)

  def setup
    super # IntegrationTest setup — SEC-003 rate_limit 캐시를 비운다(12번째 로그인 429 방지)
    travel_to NOW
    @original_z_ai = Rails.application.credentials.config[:z_ai]
    Rails.application.credentials.config[:z_ai] = { api_key: "fake-zai-key-for-dashboard-test" }
    Rails.application.credentials.instance_variable_set(:@options, nil)
  end

  def teardown
    Rails.application.credentials.config[:z_ai] = @original_z_ai
    Rails.application.credentials.instance_variable_set(:@options, nil)
    travel_back
  end

  test "비로그인으로 대시보드에 접근하면 로그인 화면으로 보낸다(SEC-001)" do
    get root_path

    assert_response :redirect
    assert_includes URI(response.location).path, login_path
  end

  test "로그인하면 대시보드가 200으로 열리고 60초 부분 갱신 프레임이 있다(9.2)" do
    log_in_as
    create_connection!

    get root_path

    assert_response :success
    # src 없음 — Turbo 자동 로드 제거. 갱신은 Stimulus 컨트롤러가 /dashboard_live를 fetch해 교체한다(2026-12-13·9.2)
    assert_select "turbo-frame#dashboard_live[data-controller='dashboard-refresh']"
    assert_select "turbo-frame#dashboard_live[data-dashboard-refresh-target='frame']"
    assert_select "turbo-frame#dashboard_live[src]", count: 0
  end

  test "비로그인으로 대시보드 live 프레임에 접근하면 로그인 화면으로 보낸다(SEC-001)" do
    get dashboard_live_path

    assert_response :redirect
    assert_includes URI(response.location).path, login_path
  end

  test "로그인하면 대시보드 live 프레임이 200으로 열린다(SEC-001)" do
    log_in_as

    get dashboard_live_path

    assert_response :success
    assert_select "turbo-frame#dashboard_live"
  end

  test "다음 수집까지 표기가 한국어로 나온다(datetime.distance_in_words 누락 회귀 방지)" do
    log_in_as
    create_connection!
    # 다음 수집 = last_attempt_at + 수집 주기(COL-005) — 기본 1분
    CollectionState.create!(last_attempt_at: NOW)
    interval = BotSetting.current.collection_interval_minutes.minutes

    get root_path

    assert_response :success
    assert_not_includes response.body, "Translation missing"
    expected = distance_of_time_in_words(NOW, NOW + interval, include_seconds: true)
    assert_includes response.body, ">#{expected}</dd>"
  end

  test "지표 카드 링크가 댓글함 필터(status·period 파라미터)로 이동한다(DSH-002)" do
    log_in_as

    get root_path

    # link_to가 &를 &amp;로 이스케이프하므로 이스케이프된 꼴로 단언한다
    {
      "새 댓글" => "/comment_inbox?period=today", # W5 — 수치(전체·오늘)와 링크 일치
      "발송 완료" => "/comment_inbox?status=posted&amp;period=today",
      "승인 대기" => "/comment_inbox?status=pending_approval&amp;period=today",
      "보류" => "/comment_inbox?status=hold&amp;period=today",
      "실패" => "/comment_inbox?status=failed&amp;period=today"
    }.each do |label, path|
      assert_includes response.body, path, "지표 '#{label}' 카드의 링크가 #{path}이어야 한다"
    end
    assert_includes response.body, "/comment_inbox?period=today" # 오늘 목록 '전체 보기'
  end

  test "연결이 없으면 처음 사용 안내 1단계(연결)를 보여준다(DSH-004)" do
    log_in_as

    get root_path

    assert_includes response.body, "① 인스타그램 계정을 연결해 주세요"
    assert_not_includes response.body, "② 계정주인의 말투를 학습"
  end

  test "연결됐지만 학습 전이면 2단계(학습)를 보여준다(DSH-004)" do
    log_in_as
    create_connection! # learning_state nil → 'never'

    get root_path

    assert_includes response.body, "② 계정주인의 말투를 학습시켜 주세요"
    assert_not_includes response.body, "① 인스타그램 계정을 연결"
    assert_not_includes response.body, "③ 봇을 켜면"
  end

  test "학습이 끝났지만 봇이 꺼져 있으면 3단계(켜기)를 보여준다(DSH-004)" do
    log_in_as
    create_connection!
    BotSetting.current.update!(learning_state: "succeeded", learned_at: NOW)

    get root_path

    assert_includes response.body, "③ 봇을 켜면 준비가 끝납니다"
    assert_not_includes response.body, "① 인스타그램 계정을 연결"
    assert_not_includes response.body, "② 계정주인의 말투를 학습"
  end

  test "연결·학습·봇 켜기가 모두 충족되면 처음 사용 안내를 숨긴다(DSH-004)" do
    log_in_as
    create_connection!
    BotSetting.current.update!(learning_state: "succeeded", learned_at: NOW, enabled: true)

    get root_path

    assert_not_includes response.body, "① 인스타그램 계정을 연결"
    assert_not_includes response.body, "③ 봇을 켜면"
  end

  test "오늘 달린 댓글은 최신 10건만 최신순으로 보여준다(9.2)" do
    log_in_as
    11.times do |i|
      create_comment!(post: create_post!, text: "댓글-#{i}",
                      commented_at: NOW - (12 - i).minutes) # i가 클수록 최신
    end

    get root_path

    assert_response :success
    body = response.body
    assert_includes body, "댓글-10" # 가장 최신
    assert_not_includes body, "댓글-0" # 가장 오래된 것은 잘린다
    # 오늘 이전의 댓글은 나오지 않는다(DSH-001)
    CollectionTestData.create_comment!(post: create_post!, text: "어제 댓글",
                                       commented_at: Time.zone.local(2026, 12, 11, 20, 0, 0),
                                       created_at: Time.zone.local(2026, 12, 11, 20, 0, 0))
    get root_path
    assert_not_includes response.body, "어제 댓글"
  end

  test "대댓글이 달린 댓글도 봇 답글 상태 배지와 함께 나온다(500 회귀 — comment.replies는 대댓글이다)" do
    log_in_as
    create_connection!
    post = create_post!
    comment = create_comment!(post: post, text: "대댓글 있는 댓글")
    create_owner_reply!(parent: comment) # 계정주인 대댓글 — 같은 표(parent_id), status 열이 없다(LRN-001·11.2)
    InstagramReply.create!(instagram_comment: comment, text: "보류 답글", mode: "approval", status: "hold")

    get root_path

    assert_response :success
    assert_includes response.body, "대댓글 있는 댓글"
    assert_includes response.body, "보류" # 봇 답글(InstagramReply) 상태 배지
  end

  test "봇 답글이 활성(pending)이면 이력보다 활성 행을 배지로 보여준다(GEN-011)" do
    log_in_as
    create_connection!
    post = create_post!
    comment = create_comment!(post: post, text: "활성 답글 댓글")
    InstagramReply.create!(instagram_comment: comment, text: "거절된 이력", mode: "approval",
                           status: "rejected", created_at: NOW - 2.minutes)
    InstagramReply.create!(instagram_comment: comment, text: "대기 답글", mode: "approval",
                           status: "pending", created_at: NOW - 1.minute)

    get root_path

    assert_response :success
    # 댓글 행 배지는 활성 행(생성·승인 대기) — '거절됨' 배지는 오늘 생성된 답글 카드의 이력 1곳만(GEN-011)
    assert_includes response.body, "생성·승인 대기"
    assert_equal 1, response.body.scan(">거절됨</span>").size
  end

  test "오늘 생성된 답글은 최신 10건만 보여준다(9.2)" do
    log_in_as
    post = create_post!
    11.times do |i|
      comment = create_comment!(post: post)
      InstagramReply.create!(instagram_comment: comment, text: "답글-#{i}", mode: "approval",
                             status: "pending", created_at: NOW - (12 - i).minutes)
    end

    get root_path

    body = response.body
    assert_includes body, "답글-10"
    assert_not_includes body, "답글-0"
  end

  test "오늘 달린 댓글이 없으면 빈 상태 문구를 보여준다" do
    log_in_as

    get root_path

    assert_includes response.body, "오늘 달린 댓글이 아직 없습니다"
  end

  # --- 답방 대기 카드(9.6 — DSH-002·003) ---

  test "답방 대기가 있으면 카드를 보여주고 클릭 시 답방 화면 경로다(DSH-002)" do
    log_in_as
    create_comment!(post: create_post!, username: "foodie1", created_at: NOW - 1.hour)

    get root_path

    assert_includes response.body, "답방 대기"
    assert_includes response.body, reciprocal_visits_path
  end

  test "답방 대기가 0명이면 카드를 표시하지 않는다(DSH-003 조치 필요 항목만)" do
    log_in_as

    get root_path

    assert_not_includes response.body, "답방 대기"
  end

  # --- 승인 대기 함(N1·9.2·RPL-001 — Phase 6-4) ---

  test "approve_all은 pending 답글을 모두 승인해 posted로 만들고 SendRepliesJob을 큐에 넣는다(9.2·RPL-001)" do
    log_in_as
    create_connection!
    post = create_post!
    replies = 2.times.map do |i|
      comment = create_comment!(post: post)
      InstagramReply.create!(instagram_comment: comment, text: "답글-#{i}", mode: "approval", status: "pending")
    end

    assert_enqueued_with(job: SendRepliesJob) do
      post dashboards_approve_all_path
    end

    assert_redirected_to root_path
    replies.each do |reply|
      reloaded = reply.reload
      assert_not_nil reloaded.approved_at          # 운영자 명시 승인 기록(RPL-001)
      assert_equal "pending", reloaded.status      # posted 전환은 SendRepliesJob이 수행(RPL-007)
    end
  end

  test "approve_all은 auto 모드 행은 건드리지 않는다(모드 불일치 스킵 — RPL-001)" do
    log_in_as
    create_connection!
    post = create_post!
    comment = create_comment!(post: post)
    auto_reply = InstagramReply.create!(instagram_comment: comment, text: "자동 답글", mode: "auto", status: "pending")

    post dashboards_approve_all_path

    assert_redirected_to root_path
    assert_equal "pending", auto_reply.reload.status
    assert_nil auto_reply.reload.approved_at
  end

  test "자동 모드에서는 승인 대기 함 구역을 렌더하지 않는다(N3·9.2)" do
    log_in_as
    create_connection!
    BotSetting.current.update!(mode: "auto")

    get root_path

    assert_response :success
    assert_not_includes response.body, "승인 대기 함"
  end

  test "운영자가 직접 대댓글을 단 댓글의 pending 답글은 승인 대기 함과 전체 승인에서 제외된다(RPL-001·004)" do
    log_in_as
    create_connection!
    BotSetting.current.update!(learning_state: "succeeded", learned_at: NOW, enabled: true, mode: "approval")
    post = create_post!

    # 제외 대상 — 댓글에 운영자 대댓글(author_kind: "owner")이 있으면 봇 pending 답글은 승인 함에서 빠진다
    answered_comment = create_comment!(post: post, text: "운영자가 직접 답한 댓글")
    create_owner_reply!(parent: answered_comment)
    excluded_reply = InstagramReply.create!(instagram_comment: answered_comment, text: "제외될 답글",
                                            mode: "approval", status: "pending")

    # 정상 대상 — 운영자 대댓글이 없는 pending 답글은 그대로 표시된다
    normal_comment = create_comment!(post: post, text: "정상 댓글")
    kept_reply = InstagramReply.create!(instagram_comment: normal_comment, text: "유지될 답글",
                                        mode: "approval", status: "pending")

    get root_path

    assert_response :success
    # 승인 대기 함 배지·'전체 승인' 확인 문구 — 제외된 답글은 포함되지 않는다(1건)
    assert_includes response.body, "승인 대기 1건"
    assert_includes response.body, 'data-turbo-confirm="승인 대기 답글 1건을 모두 승인해 발송하시겠습니까?"'
    assert_not_includes response.body, "승인 대기 2건"
    assert_includes response.body, "유지될 답글"

    # 전체 승인도 제외 대상은 승인하지 않는다(RPL-001)
    assert_enqueued_with(job: SendRepliesJob) do
      post dashboards_approve_all_path
    end
    assert_redirected_to root_path
    assert_not_nil kept_reply.reload.approved_at
    assert_nil excluded_reply.reload.approved_at
    assert_equal "pending", excluded_reply.reload.status
  end

  test "승인 대기 함 행에 문구 수정 폼이 렌더된다(RPL-011·10.2 운영 피드백)" do
    log_in_as
    create_connection!
    # 처음 사용 안내 3단계 모두 충족 + 승인 모드 — 승인 대기 함이 렌더되려면 필요하다(DSH-004·9.2)
    BotSetting.current.update!(learning_state: "succeeded", learned_at: NOW, enabled: true, mode: "approval")
    post = create_post!
    comment = create_comment!(post: post)
    InstagramReply.create!(instagram_comment: comment, text: "대기 답글", mode: "approval", status: "pending")

    get root_path

    assert_includes response.body, revise_comment_inbox_path(comment)
    assert_includes response.body, "대기 답글"
  end
end
