# frozen_string_literal: true

# 말투 학습 화면 — 연결 화면의 '다시 학습' 버튼(PRD 9.5). 외부 API 호출은 잡 안에서만 한다.
class ToneLearningsController < ApplicationController
  # POST /tone_learning — 학습 잡을 큐에 넣기만 한다(LRN-006). 실행 시점 세 곳이 같은 잡을 쓴다.
  def create
    LearnToneJob.perform_later
    redirect_to instagram_connection_path, notice: "말투를 학습하고 있습니다. 잠시 후 결과가 표시됩니다.", status: :see_other
  end
end
