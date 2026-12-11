# frozen_string_literal: true

module ToneLearningsHelper
  LEARNING_STATE_TEXT = {
    "running" => "학습 중",
    "interrupted" => "학습 중단",
    "succeeded" => "학습 완료",
    "failed" => "학습 실패",
    "never" => "학습 전"
  }.freeze

  LEARNING_STATE_CLASS = {
    "running" => "bg-gray-100 text-gray-600 ring-1 ring-inset ring-gray-500/10",
    "succeeded" => "bg-green-50 text-green-700 ring-1 ring-inset ring-green-600/20",
    "failed" => "bg-red-50 text-red-700 ring-1 ring-inset ring-red-600/20",
    "interrupted" => "bg-red-50 text-red-700 ring-1 ring-inset ring-red-600/20",
    "never" => "bg-gray-100 text-gray-600 ring-1 ring-inset ring-gray-500/10"
  }.freeze

  def learning_state_text(state)
    LEARNING_STATE_TEXT.fetch(state, state)
  end

  def learning_state_class(state)
    LEARNING_STATE_CLASS.fetch(state, "bg-gray-100 text-gray-600 ring-1 ring-inset ring-gray-500/10")
  end
end
