module ApplicationHelper
  # 상태 배지 색 토큰(PRD 13.1~13.2) — 주의/오류는 조치 필요 상태에만 쓴다.
  STATUS_BADGE_TONES = {
    success: "border-green-200 bg-green-50 text-green-700",
    warn: "border-amber-200 bg-amber-50 text-amber-800",
    danger: "border-red-200 bg-red-50 text-red-700",
    info: "border-sky-200 bg-sky-50 text-sky-700",
    neutral: "border-gray-200 bg-gray-100 text-gray-600"
  }.freeze

  # 댓글함 처리 상태의 배지 톤 매핑(12.5 — 색+텍스트 병기) — 주의(amber)·오류(red)는
  # 조치 필요 상태에만 쓴다. 테이블 행(_row)과 모바일 카드(_row_card)가 공유한다.
  INBOX_BADGE_TONES = {
    pending: :warn,
    hold: :warn,
    posting: :neutral,
    posted: :success,
    failed: :danger,
    rejected: :neutral,
    deleted: :neutral,
    owner_answered: :neutral,
    skipped: :neutral,
    unprocessed: :neutral
  }.freeze

  def inbox_badge_tone(status)
    INBOX_BADGE_TONES.fetch(status.to_sym, :neutral)
  end

  # 게시글 초안 상태 문구(9.7) — 컨트롤러의 상태 거절 안내 문구에서도 쓴다.
  POST_DRAFT_STATUS_LABELS = {
    "draft" => "작성 중",
    "generating" => "초안 생성 중",
    "approved" => "승인 대기",
    "scheduled" => "예약 발행",
    "publishing" => "발행 중",
    "published" => "발행 완료",
    "failed" => "실패"
  }.freeze

  # 초안 상태 배지 톤(12.5 — 색+텍스트 병기) — 주의(amber)·오류(red)는 조치 필요 상태에만.
  POST_DRAFT_BADGE_TONES = {
    "draft" => :warn,
    "generating" => :neutral,
    "approved" => :warn,
    "scheduled" => :info,
    "publishing" => :neutral,
    "published" => :success,
    "failed" => :danger
  }.freeze

  def post_draft_status_label(status)
    POST_DRAFT_STATUS_LABELS.fetch(status.to_s, status.to_s)
  end

  def post_draft_badge_tone(status)
    POST_DRAFT_BADGE_TONES.fetch(status.to_s, :neutral)
  end

  # 화면 제목 슬롯 — 컨트롤러에서 page_title("...")로 저장하면 레이아웃 헤더에 표시된다.
  def page_title(title)
    content_for :page_title, title
  end

  # 상태 배지(13.2 — 색+텍스트 병기). dot: true면 앞에 상태점을 붙인다.
  def status_badge(text, tone: :neutral, dot: false)
    classes = STATUS_BADGE_TONES.fetch(tone.to_sym, STATUS_BADGE_TONES[:neutral])
    dot_span = dot ? status_dot(tone.to_sym) : nil
    content_tag :span, class: "inline-flex items-center gap-1.5 rounded-full border px-2.5 py-0.5 text-xs font-medium #{classes}" do
      dot ? safe_join([ dot_span, text ]) : text
    end
  end

  # 상태점(원형 span) — 배지 배경(50/100 톤)에 묻히지 않게 진한 단색(리뷰 MINOR: bg-current는
  # Tailwind 빌드 순서상 배경 유틸리티에 덮인다). 톤은 STATUS_BADGE_TONES와 짝을 이룬다.
  STATUS_DOT_TONES = {
    success: "bg-green-600",
    warn: "bg-amber-500",
    danger: "bg-red-600",
    info: "bg-sky-600",
    neutral: "bg-gray-400"
  }.freeze

  def status_dot(tone)
    solid = STATUS_DOT_TONES.fetch(tone.to_sym, "bg-gray-400")
    content_tag :span, "", class: "inline-block size-1.5 shrink-0 rounded-full #{solid}"
  end

  # 사이드바·상단 내비 항목 — active면 주색(indigo) 배경, 아니면 중립.
  def nav_item(label, path, active: false)
    classes = active ? "bg-indigo-50 text-indigo-700 font-semibold" : "text-gray-700 hover:bg-gray-100 hover:text-gray-900"
    link_to label, path, class: "flex items-center rounded-lg px-3 py-2 text-sm transition-colors #{classes}"
  end
end
