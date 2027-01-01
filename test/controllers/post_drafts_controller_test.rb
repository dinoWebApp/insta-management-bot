# frozen_string_literal: true

require "test_helper"

# 웨이브 A·B의 잡 파일이 아직 없을 수 있다(병렬 배치) — 있으면 진짜 잡을, 없으면 임시 더미를 쓴다.
# defined?는 autoload를 트리거하므로 A·B 파일이 생기면 자동으로 진짜 잡으로 전환된다.
unless defined?(GeneratePostCaptionJob)
  class GeneratePostCaptionJob < ApplicationJob
    def perform(_draft_id); end
  end
end
unless defined?(PublishPostDraftJob)
  class PublishPostDraftJob < ApplicationJob
    def perform(_draft_id); end
  end
end

# 게시글 작성 컨트롤러(9.7·F10) — 인증·초안 CRUD·사진 추가(JSON)·초안 생성 큐잉·발행 큐잉·삭제.
# 외부 API 실호출 없음(PRD 12.6) — 잡은 큐에 넣기만 한다.
class PostDraftsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @upload_dir = Dir.mktmpdir("post_drafts_controller_test", Rails.root.join("tmp"))
    @drafts = []
  end

  teardown do
    @drafts.each(&:cleanup_images!) # ImageStore가 storage/uploads에 남긴 사진 디렉터리 정리
  end

  def draft(**overrides)
    record = PostDraft.create!({ description: "고기파티 사진 설명" }.merge(overrides))
    @drafts << record
    record
  end

  def jpeg_file(name: "photo.jpg", content: "\xFF\xD8\xFF\xE0jpeg-body".b)
    FileUtils.mkdir_p(@upload_dir)
    path = File.join(@upload_dir, name)
    File.binwrite(path, content)
    Rack::Test::UploadedFile.new(path, "image/jpeg", original_filename: name)
  end

  # --- 접근 제어(SEC-001) ---

  test "비로그인 GET(index·new·edit)도 로그인 화면으로 보낸다(SEC-001)" do
    record = draft
    get post_drafts_path
    assert_redirected_to login_path
    get new_post_draft_path
    assert_redirected_to login_path
    get edit_post_draft_path(record)
    assert_redirected_to login_path
  end

  test "비로그인 POST 행 작업도 로그인 화면으로 보낸다(SEC-001)" do
    record = draft
    post add_image_post_draft_path(record)
    assert_redirected_to login_path
    post generate_caption_post_draft_path(record)
    assert_redirected_to login_path
    post publish_post_draft_path(record)
    assert_redirected_to login_path
    delete post_draft_path(record)
    assert_redirected_to login_path
    assert_equal "draft", record.reload.status
  end

  # --- 목록·작성 ---

  test "index는 200으로 목록을 렌더링한다" do
    log_in_as
    record = draft(status: "published", caption: "오늘 고기파티 완판")
    get post_drafts_path
    assert_response :success
    assert_match "고기파티 완판", response.body
    assert_match ApplicationHelper::POST_DRAFT_STATUS_LABELS.fetch(record.status), response.body
  end

  # --- 상태 탭(9.7 목록) ---

  test "tab=scheduled은 scheduled만 예약 시각 임박순으로 보여준다" do
    log_in_as
    later = draft(status: "scheduled", scheduled_at: 2.days.from_now, caption: "늦은 예약")
    sooner = draft(status: "scheduled", scheduled_at: 1.day.from_now, caption: "가까운 예약")
    draft(status: "published", caption: "이미 올라감")
    get post_drafts_path, params: { tab: "scheduled" }
    assert_response :success
    assert_match "가까운 예약", response.body
    assert_match "늦은 예약", response.body
    assert_no_match "이미 올라감", response.body
    # 임박한 예약(sooner)이 먼저 렌더되는지 — DOM 순서 단언
    assert_operator response.body.index("가까운 예약"), :<, response.body.index("늦은 예약")
  end

  test "tab=drafting은 draft·generating을 포함하고 published를 배제한다" do
    log_in_as
    draft(caption: "작성 중 초안")
    draft(status: "generating", caption: "생성 중 초안")
    draft(status: "published", caption: "이미 올라감")
    get post_drafts_path, params: { tab: "drafting" }
    assert_response :success
    assert_match "작성 중 초안", response.body
    assert_match "생성 중 초안", response.body
    assert_no_match "이미 올라감", response.body
  end

  test "tab=published는 published만 보여준다" do
    log_in_as
    done = draft(status: "published", caption: "완료 게시물")
    draft(caption: "작성 중 초안")
    get post_drafts_path, params: { tab: "published" }
    assert_response :success
    assert_match "완료 게시물", response.body
    assert_no_match "작성 중 초안", response.body
  end

  test "tab 무관값은 all로 폴백해 전체를 보여준다" do
    log_in_as
    draft(caption: "작성 중 초안")
    done = draft(status: "published", caption: "완료 게시물")
    get post_drafts_path, params: { tab: "bogus" }
    assert_response :success
    assert_match "작성 중 초안", response.body
    assert_match "완료 게시물", response.body
    assert_equal done.caption, "완료 게시물"
  end

  test "create는 description 필수 — 빈 값이면 422로 new를 다시 그린다" do
    log_in_as
    assert_no_difference "PostDraft.count" do
      post post_drafts_path, params: { post_draft: { description: "" } }
    end
    assert_response :unprocessable_entity
  end

  test "create는 초안을 만들고 edit으로 리다이렉트한다" do
    log_in_as
    assert_difference "PostDraft.count", 1 do
      post post_drafts_path, params: { post_draft: { description: "소고기 미역국", memo: "국물 강조" } }
    end
    record = PostDraft.order(:created_at).last
    assert_equal "draft", record.status
    assert_equal 0, record.images_count
    assert_redirected_to edit_post_draft_path(record)
    @drafts << record
  end

  # 단일 화면 통합 플로우(9.7) — JS가 create(JSON) 응답으로 다음 단계 URL을 받아 이어서 진행한다.
  test "create는 JSON 요청에 다음 단계 URL 4개를 돌려준다" do
    log_in_as
    assert_difference "PostDraft.count", 1 do
      post post_drafts_path, params: { post_draft: { description: "소고기 미역국", memo: "국물 강조" } },
           headers: { "Accept": "application/json" }
    end
    assert_response :success
    record = PostDraft.order(:created_at).last
    @drafts << record
    body = JSON.parse(response.body)
    assert_equal record.id, body["id"]
    assert_equal add_image_post_draft_path(record), body["add_image_url"]
    assert_equal generate_caption_post_draft_path(record), body["generate_caption_url"]
    assert_equal edit_post_draft_path(record), body["edit_url"]
  end

  test "create는 JSON 요청에서 description 누락을 422로 거절한다" do
    log_in_as
    assert_no_difference "PostDraft.count" do
      post post_drafts_path, params: { post_draft: { description: "" } },
           headers: { "Accept": "application/json" }
    end
    assert_response :unprocessable_entity
    body = JSON.parse(response.body)
    assert body["errors"].present?
  end

  # --- 수정 ---

  test "update는 description·memo·caption을 저장한다(작성 중)" do
    log_in_as
    record = draft(caption: "옛 캡션")
    patch post_draft_path(record), params: { post_draft: { description: "바뀐 설명", memo: "메모", caption: "새 캡션" } }
    assert_redirected_to edit_post_draft_path(record)
    record.reload
    assert_equal "바뀐 설명", record.description
    assert_equal "메모", record.memo
    assert_equal "새 캡션", record.caption
  end

  test "update는 생성 중(generating) 상태의 캡션 수정을 거절한다" do
    log_in_as
    record = draft(status: "generating", caption: "생성 중 캡션")
    patch post_draft_path(record), params: { post_draft: { caption: "잠겨 캡션" } }
    assert_redirected_to edit_post_draft_path(record)
    assert_equal "생성 중 캡션", record.reload.caption
  end

  test "update는 캡션이 없는 초안(생성 전)의 caption 파라미터를 무시한다" do
    log_in_as
    record = draft # caption nil — 화면에 캡션 편집칸이 없는 상태
    patch post_draft_path(record), params: { post_draft: { description: "설명만 바꿈", caption: "따옥 캡션" } }
    assert_redirected_to edit_post_draft_path(record)
    record.reload
    assert_equal "설명만 바꿈", record.description
    assert_nil record.caption
  end

  test "update는 scheduled 초안의 caption 수정을 저장한다(발행 전까지 수정 가능 — PUB-001)" do
    log_in_as
    record = draft(status: "scheduled", scheduled_at: 1.day.from_now, caption: "예약된 캡션")
    patch post_draft_path(record), params: { post_draft: { caption: "예약 변경한 캡션" } }
    assert_redirected_to edit_post_draft_path(record)
    record.reload
    assert_equal "예약 변경한 캡션", record.caption
  end

  test "scheduled 초안의 index 행에는 이어서 편집 버튼이 노출된다(운영 실측 — [삭제]만 보이던 결함)" do
    log_in_as
    draft(status: "scheduled", scheduled_at: 1.day.from_now, caption: "예약된 캡션")
    get post_drafts_path, params: { tab: "scheduled" }
    assert_response :success
    assert_match "이어서 편집", response.body
    assert_match edit_post_draft_path(PostDraft.find_by(status: "scheduled")), response.body
  end

  # --- 사진 추가(JS fetch JSON 전용) ---

  test "add_image는 JPEG를 저장하고 ok JSON을 돌려준다" do
    log_in_as
    record = draft
    post add_image_post_draft_path(record), params: { file: jpeg_file },
         headers: { "Accept": "application/json" }
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal true, body["ok"]
    assert_equal 1, body["images_count"]
    assert_equal draft_image_path(record.image_token, 1), body["url"]
    assert_equal 1, record.reload.images_count
    assert File.file?(record.image_path_on_disk(1))
  end

  test "add_image는 PNG 위장 파일을 422 한글 안내로 거절한다" do
    log_in_as
    record = draft
    post add_image_post_draft_path(record), params: { file: jpeg_file(name: "photo.png", content: "\x89PNGfake".b) },
         headers: { "Accept": "application/json" }
    assert_response :unprocessable_entity
    body = JSON.parse(response.body)
    assert_equal false, body["ok"]
    assert body["message"].match?(/JPEG/)
    assert_equal 0, record.reload.images_count
  end

  test "add_image는 11장째를 422로 거절한다" do
    log_in_as
    record = draft(images_count: PostDraft::MAX_IMAGES)
    post add_image_post_draft_path(record), params: { file: jpeg_file },
         headers: { "Accept": "application/json" }
    assert_response :unprocessable_entity
    body = JSON.parse(response.body)
    assert_equal false, body["ok"]
    assert body["message"].include?("10장")
  end

  test "index는 10분 지난 publishing을 approved로 복귀시켜 목록에 보여준다(M1)" do
    log_in_as
    record = draft(status: "publishing")
    record.update_columns(updated_at: 11.minutes.ago)

    get post_drafts_path

    assert_response :success
    assert_equal "approved", record.reload.status
    assert_equal "temporary", record.failure_kind
  end

  test "add_image는 발행 중(publishing)·완료(published) 초안을 422로 거절한다(W3)" do
    log_in_as
    publishing = draft(status: "publishing")
    post add_image_post_draft_path(publishing), params: { file: jpeg_file },
         headers: { "Accept": "application/json" }
    assert_response :unprocessable_entity
    body = JSON.parse(response.body)
    assert_equal false, body["ok"]
    assert_match "사진을 추가할 수 없습니다", body["message"]
    assert_equal 0, publishing.reload.images_count

    published = draft(status: "published", images_count: 1)
    post add_image_post_draft_path(published), params: { file: jpeg_file },
         headers: { "Accept": "application/json" }
    assert_response :unprocessable_entity
    assert_equal 1, published.reload.images_count
  end

  # --- 초안 생성 큐잉 ---

  test "generate_caption은 잡을 큐에 넣고 generating으로 바꾼 뒤 진행 안내를 보낸다" do
    log_in_as
    record = draft
    assert_enqueued_with job: GeneratePostCaptionJob, args: [ record.id ] do
      post generate_caption_post_draft_path(record)
    end
    assert_redirected_to edit_post_draft_path(record)
    assert_match "진행 중", flash[:notice]
    assert_equal "generating", record.reload.status
  end

  test "generate_caption은 생성 중 재요청을 거절한다(초당 중복 클릭 방어)" do
    log_in_as
    record = draft(status: "generating")
    assert_no_enqueued_jobs do
      post generate_caption_post_draft_path(record)
    end
    assert_match "이미 초안 생성 중입니다", flash[:alert]
    assert_equal "generating", record.reload.status
  end

  # --- 발행 큐잉 ---

  test "publish는 draft를 승인하고 발행 잡을 큐에 넣는다" do
    log_in_as
    record = draft(images_count: 2)
    assert_enqueued_with job: PublishPostDraftJob, args: [ record.id ] do
      post publish_post_draft_path(record)
    end
    assert_redirected_to edit_post_draft_path(record)
    assert_match "발행을 진행 중", flash[:notice]
    assert_equal "approved", record.reload.status
  end

  test "publish는 사진 0장 draft를 거절한다" do
    log_in_as
    record = draft
    assert_no_enqueued_jobs do
      post publish_post_draft_path(record)
    end
    assert_match "사진을 1장 이상", flash[:alert]
    assert_equal "draft", record.reload.status
  end

  test "publish는 approved 상태를 통과시켜 발행 잡을 큐에 넣는다" do
    log_in_as
    record = draft(status: "approved", images_count: 1)
    assert_enqueued_with job: PublishPostDraftJob, args: [ record.id ] do
      post publish_post_draft_path(record)
    end
    assert_equal "approved", record.reload.status # mark_publishing!은 잡이 호출한다
  end

  test "publish는 failed 상태를 거절한다(재발행은 temporary 복귀분만 — PUB-004)" do
    log_in_as
    record = draft(status: "failed", failure_kind: "permission", failure_message: "권한 없음")
    assert_no_enqueued_jobs do
      post publish_post_draft_path(record)
    end
    assert_match "실패", flash[:alert]
    assert_equal "failed", record.reload.status
  end

  test "publish는 published 상태를 거절한다" do
    log_in_as
    record = draft(status: "published", images_count: 1)
    assert_no_enqueued_jobs do
      post publish_post_draft_path(record)
    end
    assert_equal "published", record.reload.status
  end

  # --- 삭제 ---

  test "destroy는 사진 디렉터리까지 정리하고 삭제한다" do
    log_in_as
    record = draft
    PostDrafts::ImageStore.save!(draft: record, file: jpeg_file)
    dir = File.dirname(record.image_path_on_disk(1))
    assert File.directory?(dir)

    delete post_draft_path(record)
    assert_redirected_to post_drafts_path
    assert_not File.exist?(dir)
    assert_not PostDraft.exists?(record.id)
  end

  test "destroy는 발행 완료 초안의 삭제를 거절한다(11.5 이력 보존)" do
    log_in_as
    record = draft(status: "published")
    assert_no_difference "PostDraft.count" do
      delete post_draft_path(record)
    end
    assert_match "삭제할 수 없습니다", flash[:alert]
  end

  # --- 화면 ---

  test "edit은 작성 중 화면에 업로드·초안 재생성(캡션 있음)·승인 버튼을 렌더링한다" do
    log_in_as
    record = draft(images_count: 1, caption: "고기파티")
    get edit_post_draft_path(record)
    assert_response :success
    assert_match "post-draft-upload", response.body
    assert_match "초안 재생성", response.body # 캡션이 있으면 재생성 라벨(2026-12-29 실측)
    assert_match "승인·업로드", response.body
    assert_match draft_image_path(record.image_token, 1), response.body
  end

  test "edit은 캡션이 없는 초안에 초안 생성 버튼을 렌더링한다" do
    log_in_as
    record = draft(images_count: 1) # caption nil
    get edit_post_draft_path(record)
    assert_response :success
    assert_match "초안 생성", response.body
    assert_no_match "초안 재생성", response.body
  end

  test "edit은 사진 0장이면 승인 버튼 대신 업로드 안내를 보여준다" do
    log_in_as
    record = draft
    get edit_post_draft_path(record)
    assert_match "사진을 업로드해 주세요", response.body
    assert_no_match "승인·업로드", response.body # button_to 라벨(비활성 표시용 span과 구분)
  end

  # --- 예약 발행(PUB-007) ---

  test "schedule·cancel_schedule도 비로그인이면 로그인 화면으로 보낸다(SEC-001)" do
    record = draft
    post schedule_post_draft_path(record)
    assert_redirected_to login_path
    post cancel_schedule_post_draft_path(record)
    assert_redirected_to login_path
  end

  test "schedule은 draft를 승인 후 scheduled로 바꾸고 scheduled_at을 저장한다" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0) do
      log_in_as
      record = draft(images_count: 1)

      post schedule_post_draft_path(record), params: { scheduled_date: "2027-01-02", scheduled_time: "18:30" }

      assert_redirected_to edit_post_draft_path(record)
      record.reload
      assert_equal "scheduled", record.status
      assert_equal Time.zone.local(2027, 1, 2, 18, 30, 0), record.scheduled_at
    end
  end

  test "schedule은 과거 시각을 거절하고 approved로 유지한다" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0) do
      log_in_as
      record = draft(images_count: 1)

      post schedule_post_draft_path(record), params: { scheduled_date: "2027-01-01", scheduled_time: "08:00" }

      assert_redirected_to edit_post_draft_path(record)
      record.reload
      assert_equal "approved", record.status # 승인은 유지 — [지금 발행]도 가능
      assert_nil record.scheduled_at
      assert_includes flash[:alert], "미래"
    end
  end

  test "schedule은 날짜·시각 누락을 거절한다" do
    log_in_as
    record = draft(images_count: 1)

    post schedule_post_draft_path(record), params: { scheduled_date: "", scheduled_time: "18:30" }

    assert_redirected_to edit_post_draft_path(record)
    record.reload
    assert_equal "draft", record.status # 파라미터 검증이 승인 전 — 상태 불변
    assert_includes flash[:alert], "날짜와 시각"
  end

  test "scheduled 상태의 schedule은 예약 시각을 갱신한다(예약 변경)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0) do
      log_in_as
      record = draft(images_count: 1)
      record.update_columns(status: "scheduled", scheduled_at: 1.day.from_now)

      post schedule_post_draft_path(record), params: { scheduled_date: "2027-01-03", scheduled_time: "12:00" }

      assert_redirected_to edit_post_draft_path(record)
      record.reload
      assert_equal "scheduled", record.status
      assert_equal Time.zone.local(2027, 1, 3, 12, 0, 0), record.scheduled_at
    end
  end

  test "cancel_schedule은 scheduled를 approved로 복귀시키고 scheduled_at을 비운다" do
    log_in_as
    record = draft(images_count: 1)
    record.update_columns(status: "scheduled", scheduled_at: 1.day.from_now)

    post cancel_schedule_post_draft_path(record)

    assert_redirected_to edit_post_draft_path(record)
    record.reload
    assert_equal "approved", record.status
    assert_nil record.scheduled_at
    assert_includes flash[:notice], "예약을 취소했습니다"
  end

  test "schedule은 사진 0장 초안을 거절한다(CRITICAL-1 — 가드 실패 재큐잉 루프 원천 차단)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0)
    log_in_as
    record = draft # images_count 0

    post schedule_post_draft_path(record), params: { scheduled_date: "2027-01-02", scheduled_time: "18:30" }

    assert_redirected_to edit_post_draft_path(record)
    record.reload
    assert_equal "draft", record.status
    assert_nil record.scheduled_at
    assert_includes flash[:alert], "사진을 업로드해 주세요"
  ensure
    travel_back
  end

  test "schedule은 비정형 date/time 파라미터를 500 아닌 alert 거절로 처리한다(WARNING-2)" do
    log_in_as
    record = draft(images_count: 1)

    post schedule_post_draft_path(record), params: { scheduled_date: "2027-01-02", scheduled_time: "25:99" }

    assert_redirected_to edit_post_draft_path(record)
    assert_includes flash[:alert], "날짜와 시각을 확인"
    record.reload
    assert_equal "draft", record.status
  end

  test "edit 화면은 scheduled 상태에 예약 배지·취소·변경 폼을 렌더링한다" do
    log_in_as
    record = draft(images_count: 1)
    record.update_columns(status: "scheduled", scheduled_at: Time.zone.local(2027, 1, 2, 18, 30, 0))

    get edit_post_draft_path(record)

    assert_response :success
    assert_match "예약 취소", response.body
    assert_match "예약 변경", response.body
    assert_match "예약 발행", response.body
  end
end
