# frozen_string_literal: true

# 답방 완료 기록 — 답방 도우미(목록만, PRD 9.6·11.4). 완료를 누른 계정만 행이 생긴다(sparse).
# 외부 API 호출이 전혀 없다(PRD 12.6) — 마지막 댓글 시각은 instagram_comments에서 계산한다.
class ReciprocalVisit < ApplicationRecord
  validates :username, presence: true, uniqueness: true
  validates :reciprocated_at, presence: true

  # 답방 완료 표시(upsert·멱등) — 이미 있으면 완료 시각만 갱신한다.
  def self.mark_done!(username, at: Time.current)
    visit = find_or_create_by!(username: username) { |v| v.reciprocated_at = at }
    visit.update!(reciprocated_at: at) unless visit.reciprocated_at == at
    visit
  end

  # 완료 해제 — 기록이 없어도 오류 없이 조용히(멱등).
  def self.remove!(username)
    where(username: username).delete_all
  end
end
