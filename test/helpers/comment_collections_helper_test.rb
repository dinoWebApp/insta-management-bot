# frozen_string_literal: true

require "test_helper"

class CommentCollectionsHelperTest < ActionView::TestCase
  include CommentCollectionsHelper

  test "수집 상태 글자는 상태마다 다르다" do
    # 13.2 — 정상/지연/정지/대기
    assert_equal "정상", collection_status_text("ok")
    assert_equal "지연", collection_status_text("delayed")
    assert_equal "정지", collection_status_text("stopped")
    assert_equal "대기", collection_status_text("idle")
  end

  test "수집 상태 색 클래스 — 정상 green · 지연 amber · 정지 red · 대기 gray(13.1)" do
    assert collection_status_class("ok").include?("green")
    assert collection_status_class("delayed").include?("amber")
    assert collection_status_class("stopped").include?("red")
    assert collection_status_class("idle").include?("gray")
  end

  test "모르는 수집 상태는 글자를 그대로 돌려주고 중립 색을 쓴다" do
    assert_equal "unknown_status", collection_status_text("unknown_status")
    assert_equal collection_status_class("idle"), collection_status_class("unknown_status")
  end
end
