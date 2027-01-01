# frozen_string_literal: true

# 게시글 예약 발행(PUB-007 확장) — 예약 시각 보관 열. 인스타 API에 예약 파라미터가
# 없어 우리 앱이 scheduled_at을 보관하고 시각이 되면 발행 체인(PublishPostDraftJob)을
# 실행한다. nullable — 즉시 발행 초안은 nil을 유지한다.
class AddScheduledAtToPostDrafts < ActiveRecord::Migration[8.1]
  def change
    add_column :post_drafts, :scheduled_at, :datetime
    add_index :post_drafts, :scheduled_at
  end
end
