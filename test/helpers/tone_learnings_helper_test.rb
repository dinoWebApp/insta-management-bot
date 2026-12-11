# frozen_string_literal: true

require "test_helper"

class ToneLearningsHelperTest < ActionView::TestCase
  include ToneLearningsHelper

  test "학습 상태 글자는 상태마다 다르다" do
    # 13.2 — 상태는 색과 글자를 함께 쓴다
    assert_equal "학습 전", learning_state_text("never")
    assert_equal "학습 중", learning_state_text("running")
    assert_equal "학습 중단", learning_state_text("interrupted")
    assert_equal "학습 완료", learning_state_text("succeeded")
    assert_equal "학습 실패", learning_state_text("failed")
  end

  test "학습 상태 색 클래스 — 성공 green · 오류 red · 진행·학습 전 gray(13.1)" do
    assert learning_state_class("succeeded").include?("green")
    assert learning_state_class("failed").include?("red")
    assert learning_state_class("interrupted").include?("red")
    assert learning_state_class("running").include?("gray")
    assert learning_state_class("never").include?("gray")
  end

  test "모르는 학습 상태는 글자를 그대로 돌려주고 중립 색을 쓴다" do
    # 13.2 — 알 수 없는 상태도 화면에서 사라지지 않는다
    assert_equal "unknown_state", learning_state_text("unknown_state")
    assert_equal learning_state_class("never"), learning_state_class("unknown_state")
  end
end
