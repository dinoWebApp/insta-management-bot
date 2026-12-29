# frozen_string_literal: true

module PostDrafts
  # 캡션 초안 생성 서비스 — 게시글 생성(F10) A웨이브.
  # 사진 설명(description)·참고 메모(memo)·이 계정의 최근 게시글 캡션 예시를 Z.ai에 보내
  # 운영자 말투의 캡션 초안을 만든다. 상태 전이(draft→generating→draft)는 잡이 담당하고
  # 서비스는 상태를 건드리지 않는다 — 실패 시 잡이 mark_draft!로 원복한다.
  # 예시 캡션·말투 가이드가 없어도 사진 설명만으로 생성한다(첫 게시글 대응).
  # 재시도는 서비스 내 상한 1회 — 대상은 blank 응답·길이 초과뿐이다(Z.ai 오류는 재시도 없이 실패).
  class GenerateCaptionService
    MAX_TOKENS = 5000 # 10.2 — 본문·사고 합쳐 5000(reasoning high의 사고 토큰 수용 — 2026-12-13 운영 실측)
    TEMPERATURE = 0.9 # 표현 다양성 — 답글 생성과 동일(10.2 파라미터 기준값)
    REASONING_EFFORT = "high" # 추론 깊이 — 문맥·문법 품질(답글 생성과 동일)
    CAPTION_MAX_LENGTH = 2200 # Instagram 캡션 공식 상한
    EXAMPLE_COUNT = 10 # 최근 게시글 캡션 예시 10개
    RETRY_LIMIT = 1 # blank 응답·길이 초과 재시도 1회(Z.ai 오류는 재시도 없이 실패)

    def initialize(draft:, client: ZAi::Client.new, setting: BotSetting.current)
      @draft = draft
      @client = client
      @setting = setting
    end

    # 반환: Result(ok?·caption·message) — 실패 시 message에 한글 사유(토큰·키 미포함 — SEC-004)
    def call
      examples = InstagramPost.order(posted_at: :desc).limit(EXAMPLE_COUNT)
                              .pluck(:caption).compact_blank
      prompt = Prompt.new(draft: @draft, caption_examples: examples)
      shorter = false # 길이 초과 재생성 시 "더 짧게" 지시 추가

      RETRY_LIMIT.succ.times do
        outcome = request_caption(prompt, shorter: shorter)
        return Result.new(ok?: false, caption: nil, message: outcome.message) if outcome.is_a?(Failure)

        caption = outcome.strip
        return Result.new(ok?: true, caption: caption, message: nil) if caption.present? && caption.length <= CAPTION_MAX_LENGTH

        shorter = caption.present? # blank는 그대로 다시, 길이 초과는 더 짧게 요청
      end

      Result.new(ok?: false, caption: nil,
                 message: "캡션 생성 실패: 응답이 비어 있거나 길이 기준(#{CAPTION_MAX_LENGTH}자)을 넘었습니다")
    end

    Result = Struct.new(:ok?, :caption, :message, keyword_init: true)

    private

    # Z.ai 호출 + 파싱 — 재시도 대상은 blank 응답(파싱 실패 포함)·길이 초과뿐이고,
    # Z.ai 오류(일시 오류 포함)는 재시도 없이 Failure로 마친다(운영자가 다시 요청한다).
    # 키 없음·잘못된 요청 등도 재시도 없이 실패한다. 상태는 건드리지 않는다.
    def request_caption(prompt, shorter:)
      result = @client.chat_json(
        model: @setting.ai_model, system: prompt.system,
        user: prompt.user(shorter: shorter),
        max_tokens: MAX_TOKENS, temperature: TEMPERATURE,
        reasoning_effort: REASONING_EFFORT
      )
      parse_caption(result.content)
    rescue ZAi::ConfigurationError, ZAi::RateLimitError, ZAi::TransientError, ZAi::ResponseError,
           ZAi::AuthenticationError, ZAi::BalanceError, ZAi::SensitiveContentError, ZAi::InvalidRequestError => e
      Failure.new(message: "캡션 생성 실패: #{e.respond_to?(:code) && e.code ? e.code : e.class.name.split('::').last}")
    end

    # {"caption": "..."} 파싱 — 형식이 틀리거나 caption이 문자열이 아니면 빈 문장(재시도 대상)
    def parse_caption(content)
      parsed = JSON.parse(content.to_s)
      return parsed["caption"].to_s if parsed.is_a?(Hash) && parsed["caption"].is_a?(String)

      ""
    rescue JSON::ParserError
      ""
    end

    # 실패 — message만 사용(SEC-004: 코드·클래스명만, 본문·토큰 미포함)
    Failure = Struct.new(:message, keyword_init: true)

    # 프롬프트 — 시스템: 역할·예시 말투 준수·한글·과장 금지(10.2 ⑤ 계열 지시의 게시글 맥락 이식)·
    # JSON 스키마 / 사용자: 사진 설명(필수·중심)·참고 메모(있으면)·캡션 예시(있으면).
    class Prompt
      SHORTER_FEEDBACK = "직전 캡션이 길이 기준(2200자)을 넘었습니다. 내용을 유지하며 훨씬 더 짧게 다시 쓰세요."

      def initialize(draft:, caption_examples: [])
        @draft = draft
        @caption_examples = caption_examples
      end

      def system
        <<~SYSTEM
          너는 음식점 운영자가 인스타그램에 올리는 게시글 캡션을 대신 쓴다.
          아래 예시들의 말투·어법·이모지 사용·해시태그 패턴을 그대로 따른다.
          사진 설명에 있는 내용을 중심으로 자연스러운 게시글 캡션을 쓴다.
          캡션은 모두 한글로 쓴다. 음식 이름 등 어떤 단어도 영어 표기로 쓰지 않고 한글 표기(예: 파스타)로 쓴다.
          예시의 오타·비문은 그대로 따라 쓰지 않고 맞춤법은 바르게 쓴다(높임·어투·이모지 쓰는 습관은 유지).
          이 계정의 운영자는 한 명이다 — "저희" 같은 복수 표현을 쓰지 않고, 일상에서 쓰지 않는 문어체 표현도 쓰지 않는다.
          과장된 칭찬·홍보 문구("완전 최고", "정말 감동" 등의 부풀림)를 쓰지 않고 담백하게 쓴다.
          캡션에 가격·일정·약속·보장 같은 사실을 단정하지 않고, URL이나 링크를 넣지 않는다.
          이모지는 내용과 맞는 것만 쓰고 장식으로 늘어놓지 않는다.
          2200자 이내로 쓴다.
          반드시 JSON 한 개로만 응답한다. {"caption": "캡션 본문"} 형식으로만 답한다.
        SYSTEM
      end

      def user(shorter: false)
        sections = []
        sections << SHORTER_FEEDBACK if shorter
        sections << "## 사진 설명(이 내용을 중심으로 캡션을 쓴다)\n#{@draft.description.to_s.strip}"
        if @draft.memo.present?
          sections << "## 참고 메모(운영자가 남긴 참고 사항)\n#{@draft.memo.to_s.strip}"
        end
        if @caption_examples.present?
          lines = @caption_examples.map { |caption| "- #{caption.to_s.strip[0, 1000]}" }
          sections << "## 이 계정이 최근에 올린 게시글 캡션 예시(말투·해시태그 패턴을 따른다)\n#{lines.join("\n")}"
        end
        sections.join("\n\n")
      end
    end
  end
end
