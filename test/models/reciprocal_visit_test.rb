# frozen_string_literal: true

require "test_helper"

# 답방 완료 기록 모델(9.6·11.4) — upsert 멱등·유니크·조용한 해제를 검증한다.
class ReciprocalVisitTest < ActiveSupport::TestCase
  test "mark_done!은 신규 계정의 완료 기록을 만든다" do
    at = Time.zone.local(2026, 12, 28, 10, 0, 0)
    visit = ReciprocalVisit.mark_done!("foodie1", at: at)

    assert_equal "foodie1", visit.username
    assert_equal at, visit.reciprocated_at
    assert_equal 1, ReciprocalVisit.count
  end

  test "mark_done! 재호출은 행을 늘리지 않고 완료 시각만 갱신한다(upsert 멱등)" do
    first = Time.zone.local(2026, 12, 28, 10, 0, 0)
    second = Time.zone.local(2026, 12, 28, 18, 0, 0)
    ReciprocalVisit.mark_done!("foodie1", at: first)
    visit = ReciprocalVisit.mark_done!("foodie1", at: second)

    assert_equal 1, ReciprocalVisit.count
    assert_equal second, visit.reload.reciprocated_at
  end

  test "username은 유일해야 한다(GEN-011 유사 무결성 — 인덱스와 일치)" do
    ReciprocalVisit.create!(username: "foodie1", reciprocated_at: Time.current)

    assert_no_difference "ReciprocalVisit.count" do
      other = ReciprocalVisit.new(username: "foodie1", reciprocated_at: Time.current)
      assert_not other.valid?
      assert other.errors.key?(:username)
    end
  end

  test "username과 reciprocated_at은 필수다" do
    visit = ReciprocalVisit.new(username: "", reciprocated_at: nil)
    assert_not visit.valid?
    assert visit.errors.key?(:username)
    assert visit.errors.key?(:reciprocated_at)
  end

  test "remove!는 기록을 지운다" do
    ReciprocalVisit.mark_done!("foodie1")

    assert_difference "ReciprocalVisit.count", -1 do
      ReciprocalVisit.remove!("foodie1")
    end
  end

  test "remove!는 없는 계정도 오류 없이 조용히 통과한다(해제 멱등)" do
    assert_nothing_raised do
      ReciprocalVisit.remove!("nobody")
    end
  end
end
