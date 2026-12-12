# frozen_string_literal: true

# 답글 발송·운영자 개입 도메인(F6)의 네임스페이스 파일 —
# 디렉터리 reply_deliveries/와 같은 이름의 명시적 네임스페이스다(Zeitwerk).
module ReplyDeliveries
  # 서비스 실행 결과 — state는 :ok / :skipped / :temporary / :failed / :error.
  # :temporary는 행을 posting으로 남겨두고 잡이 재시도한다(RPL-008·009).
  Result = Struct.new(:state, :reply, :message, keyword_init: true) do
    def ok? = state == :ok
    def temporary? = state == :temporary
  end
end
