# frozen_string_literal: true

# 말투 학습 도메인 네임스페이스 — F3. 기준 상수·멘션 치환과 실패 코드 안내 문구를 둔다
# (학습 서비스·잡은 하위 파일에 둔다).
module ToneLearnings
  # 학습 범위 — 최근 30개 게시글(LRN-009)
  LEARNING_POST_LIMIT = 30
  # 프로필 생성 때 AI에 참조로 주는 예시 수(LRN-007)
  REFERENCE_EXAMPLE_COUNT = 12
  # 봇 켜기에 필요한 최소 예시 수(LRN-004)
  MIN_EXAMPLES = 10
  # 프로필 생성 입력 상한 — 예시 50쌍·텍스트 500자(PRD 10.2)
  PROFILE_INPUT_LIMIT = 50
  TEXT_LIMIT = 500
  PROFILE_MAX_TOKENS = 4000
  # AI 전송 시 방문자 아이디를 치환한다(SEC-005 — AI 요청에 방문자 아이디 미포함)
  MENTION_PATTERN = /@[A-Za-z0-9_.]+/
  MENTION_PLACEHOLDER = "@아이디"
  # 말투 프로필 7항목(PRD 10.2)
  PROFILE_KEYS = %w[addressing sentence_rhythm emoji expressions hashtags mentions avoid].freeze
  PROFILE_LABELS = {
    "addressing" => "호칭·높임",
    "sentence_rhythm" => "문장 길이와 리듬",
    "emoji" => "이모지 사용",
    "expressions" => "자주 쓰는 표현·인사·마무리 말",
    "hashtags" => "해시태그 유무",
    "mentions" => "멘션(@아이디) 습관",
    "avoid" => "쓰지 않는 표현"
  }.freeze

  # 학습 실패 코드 → 화면에 보일 사유와 해결 방법(PRD 12.5 — 무엇이 안 됐고 운영자가 뭘 하면 되는지).
  FAILURE_MESSAGES = {
    "unconnected" => "연결된 인스타그램 계정이 없습니다. 먼저 인스타그램을 연결해 주세요.",
    "no_examples" => "학습할 계정주인 답글이 없습니다. 방문자 댓글에 답글을 몇 개 더 단 뒤 다시 학습하거나 말투 가이드를 작성해 주세요.",
    "ai_key_missing" => "Z.ai API 키가 등록되어 있지 않습니다. `bin/rails credentials:edit`에서 z_ai.api_key를 등록한 뒤 다시 학습해 주세요.",
    "ai_authentication" => "Z.ai API 키가 유효하지 않습니다. 키를 확인해 다시 등록해 주세요.",
    "ai_balance" => "Z.ai 사용 잔액이 부족합니다. 잔액을 충전한 뒤 다시 학습해 주세요.",
    "ai_sensitive" => "AI가 응답을 거부했습니다(민감 내용). 잠시 뒤 다시 학습해 주세요.",
    "ai_invalid_request" => "AI 요청이 거부되었습니다. 설정의 AI 모델을 확인해 주세요.",
    "ai_rate_limited" => "AI 호출 한도를 초과했습니다. 잠시 뒤 다시 학습해 주세요.",
    "ai_temporary" => "AI 요청이 일시적으로 실패했습니다. 잠시 뒤 다시 학습해 주세요.",
    "ai_response" => "AI 응답 형식이 올바르지 않습니다. 다시 학습해 주세요.",
    "instagram_temporary" => "인스타그램 댓글 조회가 일시적으로 실패했습니다. 잠시 뒤 다시 학습해 주세요.",
    "instagram_error" => "인스타그램 댓글 조회에 실패했습니다. 연결을 확인한 뒤 다시 학습해 주세요.",
    "collection_paused" => "댓글 수집이 인스타그램 호출 한도 초과로 멈춰 있습니다. 복구 시각 뒤 다시 학습해 주세요.",
    "connection_broken" => "인스타그램 연결이 끊겼습니다. 연결을 다시 한 뒤 학습해 주세요.",
    "error" => "학습 중 오류가 생겼습니다. 잠시 뒤 다시 학습해 주세요."
  }.freeze

  # 텍스트 속 @멘션을 '@아이디'로 바꾼다(SEC-005).
  def mask_mentions(text)
    text.to_s.gsub(MENTION_PATTERN, MENTION_PLACEHOLDER)
  end

  module_function :mask_mentions
end
