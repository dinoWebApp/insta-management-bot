# frozen_string_literal: true

module CommentCollectionsHelper
  COLLECTION_STATUS_TEXT = {
    "ok" => "정상",
    "delayed" => "지연",
    "stopped" => "정지",
    "idle" => "대기"
  }.freeze

  COLLECTION_STATUS_CLASS = {
    "ok" => "bg-green-50 text-green-700 ring-1 ring-inset ring-green-600/20",
    "delayed" => "bg-amber-50 text-amber-700 ring-1 ring-inset ring-amber-600/20",
    "stopped" => "bg-red-50 text-red-700 ring-1 ring-inset ring-red-600/20",
    "idle" => "bg-gray-100 text-gray-600 ring-1 ring-inset ring-gray-500/10"
  }.freeze

  def collection_status_text(status)
    COLLECTION_STATUS_TEXT.fetch(status, status)
  end

  def collection_status_class(status)
    COLLECTION_STATUS_CLASS.fetch(status, "bg-gray-100 text-gray-600 ring-1 ring-inset ring-gray-500/10")
  end
end
