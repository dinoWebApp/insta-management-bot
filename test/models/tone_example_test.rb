# frozen_string_literal: true

require "test_helper"

class ToneExampleTest < ActiveSupport::TestCase
  test "쌍을 만들 수 있다 — 필수 열이 모두 있으면 유효하다" do
    # 11.2 — 정상
    post = CollectionTestData.create_post!
    reply = CollectionTestData.create_owner_reply!(
      parent: CollectionTestData.create_comment!(post: post), text: "감사합니다 😊"
    )

    example = ToneExample.new(
      source_comment: reply, comment_text: "방문자 댓글", reply_text: "감사합니다 😊", replied_at: 1.hour.ago
    )

    assert example.valid?
  end

  test "comment_text·reply_text·replied_at이 없으면 저장할 수 없다" do
    # 11.2 — 예외
    post = CollectionTestData.create_post!
    reply = CollectionTestData.create_owner_reply!(parent: CollectionTestData.create_comment!(post: post))

    example = ToneExample.new(source_comment: reply, comment_text: "댓글", reply_text: "답글", replied_at: 1.hour.ago)
    example.comment_text = nil
    assert_not example.valid?
    assert example.errors[:comment_text].present?

    example = ToneExample.new(source_comment: reply, comment_text: "댓글", reply_text: "답글", replied_at: 1.hour.ago)
    example.reply_text = ""
    assert_not example.valid?
    assert example.errors[:reply_text].present?

    example = ToneExample.new(source_comment: reply, comment_text: "댓글", reply_text: "답글", replied_at: 1.hour.ago)
    example.replied_at = nil
    assert_not example.valid?
    assert example.errors[:replied_at].present?
  end

  test "같은 대댓글로 쌍 2개를 만들 수 없다" do
    # GEN-011 계열 — 학습 예시 유일성
    post = CollectionTestData.create_post!
    parent = CollectionTestData.create_comment!(post: post)
    reply = CollectionTestData.create_owner_reply!(parent: parent)
    ToneExample.create!(source_comment: reply, comment_text: parent.text, reply_text: reply.text, replied_at: reply.commented_at)

    assert_raises(ActiveRecord::RecordInvalid) do
      ToneExample.create!(source_comment: reply, comment_text: "다른 내용", reply_text: "다른 답글", replied_at: 1.hour.ago)
    end
  end

  test "newest_first는 대댓글 작성 시각이 최신인 쌍부터, 같은 시각이면 늦게 만든 행부터 돌려준다" do
    # LRN-007 — 참조 예시 순서 기반
    CollectionTestData.create_example_pair!(replied_at: 3.days.ago, reply_text: "오래된 답글")
    CollectionTestData.create_example_pair!(replied_at: 1.day.ago, reply_text: "최신 답글")
    CollectionTestData.create_example_pair!(replied_at: 2.days.ago, reply_text: "중간 답글")
    # 같은 시각 2쌍 — id가 늦은 행이 먼저 나와야 한다
    same_time = 2.days.ago
    CollectionTestData.create_example_pair!(replied_at: same_time, reply_text: "같은시각-먼저")
    CollectionTestData.create_example_pair!(replied_at: same_time, reply_text: "같은시각-나중")

    texts = ToneExample.newest_first.pluck(:reply_text)

    assert_equal [ "최신 답글", "같은시각-나중", "같은시각-먼저", "중간 답글", "오래된 답글" ], texts
  end

  test "쌍의 원본 대댓글 행을 지우면 쌍도 지워진다" do
    # 11.2 — 삭제 전파
    post = CollectionTestData.create_post!
    parent = CollectionTestData.create_comment!(post: post)
    reply = CollectionTestData.create_owner_reply!(parent: parent)
    ToneExample.create!(source_comment: reply, comment_text: parent.text, reply_text: reply.text, replied_at: reply.commented_at)

    reply.destroy!

    assert_equal 0, ToneExample.count
  end
end
