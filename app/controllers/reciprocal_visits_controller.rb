# 답방 도우미(목록만, 9.6) — 로그인 필요는 ApplicationController 기본값(SEC-001).
# 외부 API 호출이 전혀 없다(PRD 12.6) — 완료 표시는 로컬 기록만 갱신한다.
class ReciprocalVisitsController < ApplicationController
  def index
    @result = ReciprocalVisits::AccountsQuery.new.call
  end

  # 답방 완료 표시 — username은 POST 본문 파라미터로 받는다(아이디의 닷(.)이 URL 세그먼트에서
  # format으로 잘리는 문제 회피). button_to는 페이지 query를 비상속하므로 파라미터는 본문으로 명시.
  def create
    if (username = normalized_username).present?
      ReciprocalVisit.mark_done!(username)
      redirect_to reciprocal_visits_path, notice: "답방을 완료로 표시했습니다.", status: :see_other
    else
      redirect_to reciprocal_visits_path, alert: "계정 아이디가 비어 있어 표시하지 못했습니다.", status: :see_other
    end
  end

  def undo
    if (username = normalized_username).present?
      ReciprocalVisit.remove!(username)
      redirect_to reciprocal_visits_path, notice: "답방 완료를 해제했습니다.", status: :see_other
    else
      redirect_to reciprocal_visits_path, alert: "계정 아이디가 비어 있어 해제하지 못했습니다.", status: :see_other
    end
  end

  private

  def normalized_username
    params[:username].to_s.strip.delete_prefix("@").presence
  end
end
