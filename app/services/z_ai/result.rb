module ZAi
  # Z.ai Chat Completions 성공 응답의 값 객체.
  # content는 choices[0].message.content 문자열 그대로이며 JSON 파싱·검증은 호출자 몫이다.
  # reasoning_content(사고 내용)는 보존하지 않고 버린다(PRD 10.2).
  Result = Struct.new(:content, :finish_reason, :usage, :raw, keyword_init: true)
end
