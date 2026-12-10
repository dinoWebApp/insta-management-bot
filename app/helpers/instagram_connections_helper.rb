module InstagramConnectionsHelper
  STATUS_TEXT = {
    "active" => "정상",
    "check_failed" => "확인 실패",
    "error" => "오류"
  }.freeze

  STATUS_CLASS = {
    "active" => "bg-green-50 text-green-700 ring-1 ring-inset ring-green-600/20",
    "check_failed" => "bg-amber-50 text-amber-700 ring-1 ring-inset ring-amber-600/20",
    "error" => "bg-red-50 text-red-700 ring-1 ring-inset ring-red-600/20"
  }.freeze

  STATUS_CLASS_NONE = "bg-gray-100 text-gray-600 ring-1 ring-inset ring-gray-500/10"

  STEP_RESULT_TEXT = {
    "passed" => [ "통과", "text-green-700" ],
    "failed" => [ "실패", "text-red-700" ],
    "skipped" => [ "건너뜀", "text-gray-500" ]
  }.freeze

  LAST_CHECK_TEXT = {
    "success" => "확인 성공",
    "failed" => "확인 실패"
  }.freeze

  def connection_status_text(status)
    return "연결 안 됨" if status.nil?

    STATUS_TEXT.fetch(status, status)
  end

  def connection_status_class(status)
    STATUS_CLASS.fetch(status, STATUS_CLASS_NONE)
  end

  def masked_token(last4)
    "••••#{last4}"
  end

  # 검사 단계(1·2·3)의 [상태 텍스트, 색 클래스]를 돌려준다. 분기는 뷰에 두지 않는다.
  def check_step_status(check, number)
    column = InstagramConnectionCheck::STEP_COLUMNS.fetch(number)
    result = check.public_send(column)
    if result == "pending" && check.running? && check.current_step_number == number
      [ "검사 중", "text-amber-700" ]
    else
      STEP_RESULT_TEXT.fetch(result, [ "대기", "text-gray-500" ])
    end
  end

  def last_check_text(connection)
    return "확인 이력 없음" if connection.last_check_state.nil?

    text = LAST_CHECK_TEXT.fetch(connection.last_check_state, connection.last_check_state)
    if connection.last_check_state == "failed" && connection.last_check_error_message.present?
      text += " — #{connection.last_check_error_message}"
    end
    text
  end
end
