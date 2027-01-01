# frozen_string_literal: true

# 게시글 작성(F10·9.7) — 초안 목록·작성·수정과 행 작업(사진 추가·초안 생성·발행).
# 시간이 걸리는 일(캡션 생성·인스타 발행)은 컨트롤러가 잡을 큐에 넣기만 하고(외부 API 호출은
# 웨이브 A·B의 Service+Job 전담), 화면은 "진행 중 — 새로고침하면 결과 표시" 안내로 마무리한다.
class PostDraftsController < ApplicationController
  before_action :set_post_draft, only: %i[edit update add_image generate_caption publish schedule cancel_schedule destroy]

  # 상태 탭 필터(9.7 목록) — all은 필터 없음. scheduled 탭만 예약 시각 임박순(운영 실사용 요구).
  TAB_FILTERS = { "all" => nil, "drafting" => %w[draft generating], "approved" => %w[approved],
                  "scheduled" => %w[scheduled], "published" => %w[published],
                  "failed" => %w[failed] }.freeze

  def index
    PostDraft.fail_stale_publishing! # 중단된 발행(publishing 10분+)을 approved로 복귀 — M1
    @post_drafts = filtered_drafts
  end

  def new
    @post_draft = PostDraft.new
  end

  def create
    @post_draft = PostDraft.new(draft_params)
    respond_to do |format|
      format.html { create_html }
      # 단일 화면 통합 플로우(9.7) — JS가 create→사진 순차 업로드→캡션 생성을 이어서 진행한다.
      # 응답에는 다음 단계 URL을 담아 JS가 서버 라우트를 몰라도 되게 한다.
      format.json do
        if @post_draft.save
          render json: { id: @post_draft.id,
                         add_image_url: add_image_post_draft_path(@post_draft),
                         generate_caption_url: generate_caption_post_draft_path(@post_draft),
                         edit_url: edit_post_draft_path(@post_draft) }
        else
          render json: { errors: @post_draft.errors.full_messages }, status: :unprocessable_entity
        end
      end
    end
  end

  def edit
    PostDraft.fail_stale_publishing! # 중단된 발행 복구 — 발행 시작 버튼이 다시 보이게(M1)
  end

  def update
    permitted = post_draft_params
    if @post_draft.update(permitted)
      redirect_to edit_post_draft_path(@post_draft), notice: "저장했습니다.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  rescue PostDraft::InvalidTransition
    redirect_to edit_post_draft_path(@post_draft), alert: "초안 생성 중에는 캡션을 수정할 수 없습니다.",
                                                   status: :see_other
  end

  # 사진 한 장 추가 — JS fetch 전용(JSON 응답). 검증 실패는 422 + 한글 안내 메시지.
  def add_image
    unless @post_draft.status == "draft"
      return render json: { ok: false, message: "발행 중이거나 완료된 초안에는 사진을 추가할 수 없습니다." },
                    status: :unprocessable_entity # W3 — 발행 중 images_count 변질 방지
    end

    result = PostDrafts::ImageStore.save!(draft: @post_draft, file: params[:file])
    if result.ok?
      render json: { ok: true, images_count: @post_draft.images_count,
                     url: draft_image_path(@post_draft.image_token, @post_draft.images_count) }
    else
      render json: { ok: false, message: result.message }, status: :unprocessable_entity
    end
  end

  # 초안 캡션 생성 시작 — draft 상태 한정(초당 중복 클릭 방어: generating이면 거절).
  def generate_caption
    unless @post_draft.status == "draft"
      redirect_to edit_post_draft_path(@post_draft),
                  alert: @post_draft.status == "generating" ? "이미 초안 생성 중입니다." : "초안 생성은 작성 중 상태에서만 할 수 있습니다.",
                  status: :see_other
      return
    end

    @post_draft.mark_generating!
    GeneratePostCaptionJob.perform_later(@post_draft.id)
    redirect_to edit_post_draft_path(@post_draft),
                notice: "초안 생성을 진행 중입니다. 1분 내외 걸리며, 새로고침하면 결과가 표시됩니다.",
                status: :see_other
  end

  # 발행 시작 — draft(승인 후 발행)·approved(재발행·이어서 발행)만 통과한다.
  # failed는 거절: 재발행은 일시 오류(temporary — 승인 대기로 복귀된 것)만 가능하다(PUB-004).
  def publish
    case @post_draft.status
    when "draft"
      if @post_draft.images_count.zero?
        redirect_to edit_post_draft_path(@post_draft), alert: "사진을 1장 이상 업로드한 뒤 발행해 주세요.",
                                                       status: :see_other
        return
      end
      unless approve_draft_cas!
        redirect_to edit_post_draft_path(@post_draft), alert: "이미 발행이 진행 중입니다. 잠시 뒤 새로고침해 주세요.",
                                                       status: :see_other
        return
      end
      start_publishing!
    when "approved"
      start_publishing!
    else
      redirect_to edit_post_draft_path(@post_draft),
                  alert: @post_draft.status == "failed" ? "발행에 실패한 초안은 그대로 다시 발행할 수 없습니다. 초안을 다시 만들어 주세요." : "지금은 발행할 수 없는 상태입니다(#{status_label}).",
                  status: :see_other
    end
  end

  # 예약 발행 등록·변경(PUB-007) — draft는 승인 후 예약, scheduled는 예약 시각 갱신을 수용한다.
  # 날짜·시각을 분리 입력받는다(iOS Safari datetime-local 대응).
  def schedule
    at = parse_schedule_time
    if at.nil?
      redirect_to edit_post_draft_path(@post_draft), alert: "예약할 날짜와 시각을 모두 선택해 주세요.", status: :see_other
      return
    end
    # 사진 0장 예약은 발행 가드 실패로 이어져 스캔 잡의 재큐잉 루프 트리거가 된다 — 원천 차단(CRITICAL-1).
    if @post_draft.images_count.zero?
      redirect_to edit_post_draft_path(@post_draft), alert: "사진을 업로드해 주세요 — 사진이 있어야 발행할 수 있습니다.", status: :see_other
      return
    end
    if @post_draft.status == "draft"
      unless approve_draft_cas!
        redirect_to edit_post_draft_path(@post_draft), alert: "이미 발행이 진행 중입니다. 잠시 뒤 새로고침해 주세요.", status: :see_other
        return
      end
      @post_draft.reload
    end
    @post_draft.schedule!(at)
    redirect_to edit_post_draft_path(@post_draft),
                notice: "#{at.strftime("%-m월 %-d일 %H:%M")}에 발행될 예정입니다 — 예약 취소와 시각 변경이 언제든 가능합니다.",
                status: :see_other
  rescue PostDraft::InvalidTransition => e
    redirect_to edit_post_draft_path(@post_draft), alert: e.message, status: :see_other
  rescue ArgumentError
    redirect_to edit_post_draft_path(@post_draft), alert: "날짜와 시각을 확인해 주세요.", status: :see_other
  end

  # 예약 취소 — scheduled → approved. [지금 발행]과 [다시 예약]이 모두 가능해진다.
  def cancel_schedule
    @post_draft.cancel_schedule!
    redirect_to edit_post_draft_path(@post_draft),
                notice: "예약을 취소했습니다 — 지금 발행하거나 다시 예약할 수 있습니다.",
                status: :see_other
  rescue PostDraft::InvalidTransition => e
    redirect_to edit_post_draft_path(@post_draft), alert: e.message, status: :see_other
  end

  def destroy
    if @post_draft.status == "published"
      redirect_to post_drafts_path, alert: "발행 완료된 초안은 이력으로 남기 때문에 삭제할 수 없습니다.", status: :see_other
      return
    end

    @post_draft.cleanup_images!
    @post_draft.destroy!
    redirect_to post_drafts_path, notice: "초안을 삭제했습니다.", status: :see_other
  end

  private

  # 탭 필터·정렬(9.7 목록) — 값이 TAB_FILTERS에 없으면 all 폴백. scheduled만 예약 시각 임박순.
  def filtered_drafts
    statuses = TAB_FILTERS.fetch(params[:tab].to_s.presence || "all", TAB_FILTERS["all"])
    scope = statuses ? PostDraft.where(status: statuses) : PostDraft.all
    if statuses == TAB_FILTERS["scheduled"]
      scope.order(scheduled_at: :asc)
    else
      scope.order(created_at: :desc)
    end
  end

  def set_post_draft
    @post_draft = PostDraft.find(params[:id])
  end

  # 비-JS 폴백(HTML) — 사진은 초안 생성 뒤 edit 화면에서 한 장씩 올린다(모바일 대용량 업로드 타임아웃 방지).
  def create_html
    if @post_draft.save
      redirect_to edit_post_draft_path(@post_draft), notice: "초안을 만들었습니다. 사진을 올려 주세요.",
                                                    status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  end

  # draft → approved 전환을 CAS로 처리한다(더블클릭 경합 방어 — PublishService와 동일 패턴).
  # 설명은 생성 시 필수 검증을 통과했으므로 상태 조건만으로 안전하다.
  def approve_draft_cas!
    PostDraft.where(id: @post_draft.id, status: "draft")
             .update_all(status: "approved", updated_at: Time.current) == 1
  end

  def start_publishing!
    PublishPostDraftJob.perform_later(@post_draft.id)
    redirect_to edit_post_draft_path(@post_draft),
                notice: "발행을 진행 중입니다 — 새로고침하면 결과가 표시됩니다.",
                status: :see_other
  end

  # date·time 입력을 서울 시각으로 조립한다(Seoul 고정 — DSH-001). 파싱 불가면 nil.
  def parse_schedule_time
    date = params[:scheduled_date].to_s.strip
    time = params[:scheduled_time].to_s.strip
    return nil if date.blank? || time.blank?

    Time.zone.parse("#{date} #{time}")
  end

  def draft_params
    params.expect(post_draft: %i[description memo])
  end

  def post_draft_params
    permitted = params.expect(post_draft: %i[description memo caption])
    # 캡션 직접 수정은 작성 중(draft)일 때만 허용한다 — 생성 중(generating)에 바꾸면
    # 잡이 돌려주는 초안과 충돌한다. generating에서 캡션을 보내면 명시적으로 거절한다.
    if permitted[:caption].present? && @post_draft.status == "generating"
      raise PostDraft::InvalidTransition, "초안 생성 중에는 캡션을 수정할 수 없습니다"
    end
    # 캡션 수정은 발행 전까지 허용한다 — scheduled는 발행 예정 상태(PUB-001)라 수정 안전.
    # generating은 여전히 거절 — 잡이 돌려주는 초안과 충돌한다.
    permitted.delete(:caption) unless %w[draft scheduled].include?(@post_draft.status)
    # 아직 캡션이 없는 초안(생성 전)에는 화면에 캡션 편집칸이 없다 — caption 파라미터가 와도 무시한다.
    permitted.delete(:caption) if permitted[:caption].present? && @post_draft.caption.blank?
    permitted
  end

  def status_label
    ApplicationHelper::POST_DRAFT_STATUS_LABELS.fetch(@post_draft.status, @post_draft.status)
  end
end
