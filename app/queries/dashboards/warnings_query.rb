# frozen_string_literal: true

module Dashboards
  # 대시보드 경고 조회 — 조치가 필요한 항목만 배열로 반환한다(DSH-003 — 없으면 빈 배열).
  # 각 항목은 원인과 해결 방법을 한국어로 담고, 이동할 화면 경로를 함께 넘긴다(9.2).
  class WarningsQuery
    Item = Struct.new(:kind, :message, :path, keyword_init: true)
    FAILED_TODAY_THRESHOLD = 5

    def initialize(now: Time.current)
      @now = now
    end

    def call
      items = []
      connection = InstagramConnection.current
      setting = BotSetting.current

      if connection&.computed_status == "error"
        items << Item.new(kind: :connection_error, path: "/instagram_connection",
                          message: "인스타그램 연결이 끊겼습니다. 연결 화면에서 토큰을 다시 등록해 주세요. 끊긴 동안 봇은 답글을 만들거나 보내지 않습니다.")
      elsif connection&.last_check_state == "failed" || connection&.computed_status == "check_failed"
        items << Item.new(kind: :check_failed, path: "/instagram_connection",
                          message: "연결 확인(하루 2회)에 실패했습니다. 연결 화면에서 확인 결과와 해결 방법을 살펴 주세요.")
      end

      # 자동 정지 — auto_stopped_at은 stop! 결선이 기록하고 봇 켜기가 해제한다(11.1·RPL-010).
      # ACC-005(연결 끊김) 경유일 수도 있어 원인을 단정하지 않는다.
      if setting.auto_stopped_at.present?
        items << Item.new(kind: :auto_stopped, path: "/bot_settings",
                          message: "봇이 자동으로 정지됐습니다 — 인스타그램 연결 화면에서 원인(계정 제한·토큰 오류)을 확인해 주세요. 확인 뒤 설정 화면에서 봇을 다시 켜 주세요.")
      end

      # 수집 정지 — 수집 상태 판정(8.3 '정지'). 연결 오류 정지는 위 경고로 이미 안내한다.
      state = CollectionState.current
      if connection.present? && state&.paused?(at: @now)
        items << Item.new(kind: :collection_paused, path: "/instagram_connection",
                          message: "댓글 수집이 일시 정지되었습니다.#{state.pause_message.presence && " 사유: #{state.pause_message}"} 연결 화면에서 사유와 복구 시각을 확인해 주세요.")
      end

      unless ZAi::Client.configured?
        items << Item.new(kind: :ai_key_missing, path: "/bot_settings",
                          message: "Z.ai API 키가 등록되어 있지 않습니다. 키를 등록해야 답글을 생성할 수 있습니다.")
      end

      # 조치 대기 기준(9.2 — 2026-12-13 운영 피드백) — 이후 새 답글로 해결된 실패 이력 행은 제외한다.
      failed_today = InstagramReply.where(status: "failed", updated_at: @now.beginning_of_day..)
                                   .where.not(Dashboards::TodayMetricsQuery::SUPERSEDED_BY_NEWER_REPLY).count
      if failed_today >= FAILED_TODAY_THRESHOLD
        items << Item.new(kind: :failed_accumulated, path: "/comment_inbox?status=failed&period=today",
                          message: "오늘 발송 실패가 #{failed_today}건 쌓였습니다. 댓글함의 실패 목록에서 사유를 확인해 주세요.")
      end

      items
    end
  end
end
