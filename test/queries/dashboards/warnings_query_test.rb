# frozen_string_literal: true

require "test_helper"

module Dashboards
  # 대시보드 경고 쿼리 — F7(PRD 9.2·DSH-003). 조치가 필요한 항목만 배열로 나오는지 검증한다.
  class WarningsQueryTest < ActiveSupport::TestCase
    include CollectionTestData

    NOW = Time.zone.local(2026, 12, 12, 10, 0, 0)

    def setup
      travel_to NOW
      @post = create_post!
      @original_z_ai = Rails.application.credentials.config[:z_ai]
      # 기본: AI 키 등록됨 — ai_key_missing 경고가 섞이지 않게 한다
      Rails.application.credentials.config[:z_ai] = { api_key: "fake-zai-key-for-warning-test" }
      Rails.application.credentials.instance_variable_set(:@options, nil)
    end

    def teardown
      Rails.application.credentials.config[:z_ai] = @original_z_ai
      Rails.application.credentials.instance_variable_set(:@options, nil)
      travel_back
    end

    def query
      Dashboards::WarningsQuery.new(now: NOW).call
    end

    def kinds
      query.map(&:kind)
    end

    test "정상 상태면 경고가 빈 배열이다(DSH-003)" do
      create_connection! # active 연결
      BotSetting.current.update!(enabled: true)
      CollectionState.current.clear_pause!

      assert_empty query
    end

    test "연결이 오류면 connection_error 경고를 낸다(ACC-005)" do
      create_connection!(last_error_code: "190", last_error_message: "토큰이 만료되었다")

      item = query.sole
      assert_equal :connection_error, item.kind
      assert_equal "/instagram_connection", item.path
    end

    test "연결 확인(하루 2회) 실패면 check_failed 경고를 낸다" do
      create_connection!(last_check_state: "failed")

      item = query.sole
      assert_equal :check_failed, item.kind
    end

    test "계정 제한 자동 정지면 auto_stopped 경고를 낸다(RPL-010)" do
      create_connection!
      BotSetting.current.update!(enabled: false, auto_stopped_at: NOW)

      assert_includes kinds, :auto_stopped
    end

    test "auto_stopped_at이 없는 수동 끄기는 경고를 내지 않는다(RPL-010 경계)" do
      create_connection!
      BotSetting.current.update!(enabled: false, auto_stopped_at: nil)

      assert_not_includes kinds, :auto_stopped
    end

    test "수집이 멈춰 있으면 collection_paused 경고를 낸다(COL-004)" do
      create_connection!
      CollectionState.current.pause_for_rate_limit!(regain_access_in: 30, at: NOW)

      item = query.find { |i| i.kind == :collection_paused }
      assert_not_nil item
      assert_includes item.message, "일시 정지"
    end

    test "복구 시각이 지났으면 수집 정지 경고를 내지 않는다(COL-004 경계)" do
      create_connection!
      state = CollectionState.current
      state.pause_for_rate_limit!(regain_access_in: 30, at: NOW - 31.minutes) # paused_until이 과거

      assert_not_includes kinds, :collection_paused
    end

    test "AI 키가 없으면 ai_key_missing 경고를 낸다(F9·RPL-014 재료)" do
      create_connection!
      Rails.application.credentials.config[:z_ai] = { api_key: "" }
      Rails.application.credentials.instance_variable_set(:@options, nil)

      item = query.find { |i| i.kind == :ai_key_missing }
      assert_not_nil item
      assert_equal "/bot_settings", item.path
    end

    test "오늘 실패가 5건이면 failed_accumulated 경고를 난다" do
      create_connection!
      5.times do
        comment = create_comment!(post: @post)
        InstagramReply.create!(instagram_comment: comment, text: "답글", mode: "approval",
                               status: "failed", failure_kind: "temporary", updated_at: NOW)
      end

      item = query.find { |i| i.kind == :failed_accumulated }
      assert_not_nil item
      assert_includes item.path, "status=failed" # M2 — 실패 누적 경고도 오늘 필터로 이동
      assert_includes item.path, "period=today"
    end

    test "오늘 실패가 4건이면 경고를 내지 않는다(임계값 5 경계)" do
      create_connection!
      4.times do
        comment = create_comment!(post: @post)
        InstagramReply.create!(instagram_comment: comment, text: "답글", mode: "approval",
                               status: "failed", failure_kind: "temporary", updated_at: NOW)
      end

      assert_not_includes kinds, :failed_accumulated
    end

    test "실패 6건 중 5건이 이후 posted 답글로 해결됐으면 경고를 내지 않는다(9.2 조치 대기 기준)" do
      create_connection!
      resolved_comment = create_comment!(post: @post)
      5.times do
        InstagramReply.create!(instagram_comment: resolved_comment, text: "답글", mode: "approval",
                               status: "failed", failure_kind: "temporary", updated_at: NOW)
      end
      # 이후 posted 답글이 같은 댓글에 달려 5건의 실패 이력이 '해결'됨
      InstagramReply.create!(instagram_comment: resolved_comment, text: "해결 답글", mode: "approval",
                             status: "posted", posted_at: NOW)
      # 조치 대기 1건
      create_comment!(post: @post)
      InstagramReply.create!(instagram_comment: create_comment!(post: @post), text: "답글",
                             mode: "approval", status: "failed", failure_kind: "temporary",
                             updated_at: NOW)

      assert_not_includes kinds, :failed_accumulated # 1건 < 임계 5
    end

    test "어제 쌓인 실패는 오늘 누적에 세지 않는다" do
      create_connection!
      5.times do
        comment = create_comment!(post: @post)
        InstagramReply.create!(instagram_comment: comment, text: "답글", mode: "approval",
                               status: "failed", failure_kind: "temporary",
                               updated_at: Time.zone.local(2026, 12, 11, 18, 0, 0))
      end

      assert_not_includes kinds, :failed_accumulated
    end
  end
end
