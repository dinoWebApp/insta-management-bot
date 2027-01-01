# frozen_string_literal: true

require "test_helper"

# 게시글 발행 서비스 검증(F10 — PUB-001~006). 외부 API는 WebMock 스텁으로 대체한다(PRD 12.6).
class PostDrafts::PublishServiceTest < ActiveSupport::TestCase
  include ConnectionTestData

  setup do
    @connection = create_connection!
    stub_instagram_media_status(creation_id: "carousel-1", codes: [ "FINISHED" ])
    stub_instagram_media_publish(account_id: ConnectionTestData::ACCOUNT_ID)
  end

  test "캐러셀 정상 — 자식 3개 → 캐러셀 컨테이너 → FINISHED → published(PUB-002)" do
    draft = create_approved_draft!(images_count: 3, caption: "오늘 고기파티 완판")
    stub_instagram_media_container(account_id: ConnectionTestData::ACCOUNT_ID,
                                   ids: [ "child-1", "child-2", "child-3" ])
    stub_instagram_carousel_container(account_id: ConnectionTestData::ACCOUNT_ID, id: "carousel-1")

    result = PostDrafts::PublishService.new(draft: draft).call

    assert result.ok?
    assert_equal "발행을 완료했습니다", result.message
    assert_equal "published", draft.status
    assert_not_nil draft.published_at # PUB-002 — 성공 응답 직후에만 발행 완료
    assert_nil draft.failure_kind
    # B1 — 캡션은 캐러셀 컨테이너 요청(query)에 실려 간다. 이 query 조건의 스텁만 등록했으므로
    # 캡션이 빠지면 WebMock 미등록 오류로 테스트가 실패한다(단언의 이중 방어).
    assert_requested :post, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ConnectionTestData::ACCOUNT_ID}/media},
                     query: hash_including("media_type" => "CAROUSEL", "caption" => "오늘 고기파티 완판"), times: 1
    # 자식 컨테이너 요청에는 caption을 보내지 않는다(Graph API 규약 — 캡션은 컨테이너에 한 번).
    assert_requested :post, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ConnectionTestData::ACCOUNT_ID}/media},
                     query: hash_including("caption" => "오늘 고기파티 완판",
                                           "is_carousel_item" => "true"), times: 0
  end

  test "단일 사진 정상 — 자식 컨테이너에 caption을 실어 바로 발행(B1)" do
    draft = create_approved_draft!(images_count: 1, caption: "소고기 미역국 한 그릇")
    stub_instagram_media_container(account_id: ConnectionTestData::ACCOUNT_ID, ids: [ "child-1" ])
    stub_instagram_media_status(creation_id: "child-1", codes: [ "FINISHED" ])
    # 캐러셀 컨테이너 스텁을 등록하지 않는다 — 호출되면 WebMock이 실호출 차단 오류로 실패시킨다.

    result = PostDrafts::PublishService.new(draft: draft).call

    assert result.ok?
    assert_equal "published", draft.status
    assert_not_nil draft.published_at
    assert_requested :post, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ConnectionTestData::ACCOUNT_ID}/media},
                     query: hash_including("caption" => "소고기 미역국 한 그릇",
                                           "image_url" => draft.image_url(1)), times: 1
  end

  test "경합 — CAS 패배(update_all 0행)면 상태를 바꾸지 않고 즉시 거절한다(C1)" do
    draft = create_approved_draft!(images_count: 1)
    claim_publishing_defeated do
      result = PostDrafts::PublishService.new(draft: draft).call
      assert_not result.ok?
      assert_equal "이미 발행이 진행 중입니다", result.message
    end
    assert_equal "approved", draft.reload.status # CAS가 막았으므로 publishing으로 못 바꾼다
    assert_nil draft.failure_kind # 경합 패배는 실패가 아니라 사유 기록 대상이 아니다
    assert_not_requested :post, %r{graph\.facebook\.com} # 외부 호출 없음
  end

  test "PUB-001 — 상태가 approved가 아니면 상태 변경 없이 실패" do
    draft = create_approved_draft!(images_count: 3)
    draft.update!(status: "draft")

    result = PostDrafts::PublishService.new(draft: draft).call

    assert_not result.ok?
    assert_equal "승인된 초안만 발행할 수 있습니다", result.message
    assert_equal "draft", draft.reload.status # 상태·사유 모두 불변
    assert_nil draft.failure_kind
  end

  test "PUB-005 — 사진이 0장이면 temporary 실패 기록" do
    draft = create_approved_draft!(images_count: 0)

    result = PostDrafts::PublishService.new(draft: draft).call

    assert_not result.ok?
    assert_equal "사진이 1장 이상 필요합니다", result.message
    assert_equal "temporary", draft.failure_kind
    assert_equal "approved", draft.reload.status # fail!은 publishing이 아니면 상태를 바꾸지 않는다
  end

  test "PUB-006 — 24시간 발행 50건을 채우면 rate_limit 실패" do
    travel_to(Time.zone.local(2026, 12, 29, 12, 0, 0))
    50.times do
      d = PostDraft.create!(description: "설명", images_count: 1, status: "published")
      d.update!(published_at: 2.hours.ago)
    end
    draft = create_approved_draft!(images_count: 1)

    result = PostDrafts::PublishService.new(draft: draft).call

    assert_not result.ok?
    assert_equal "발행 한도(50건/24시간)를 채웠습니다", result.message
    assert_equal "rate_limit", draft.failure_kind
    assert_equal "approved", draft.reload.status
  ensure
    travel_back
  end

  test "PUB-006 — 24시간이 지난 발행은 한도에 세지 않는다" do
    50.times do
      d = PostDraft.create!(description: "설명", images_count: 1, status: "published")
      d.update!(published_at: 25.hours.ago)
    end
    draft = create_approved_draft!(images_count: 1)
    stub_instagram_media_container(account_id: ConnectionTestData::ACCOUNT_ID, ids: [ "child-1" ])
    stub_instagram_media_status(creation_id: "child-1", codes: [ "FINISHED" ])

    result = PostDrafts::PublishService.new(draft: draft).call

    assert result.ok?
    assert_equal "published", draft.status
  end

  test "PUB-003 — 연결 오류(computed_status != active)면 temporary로 사유만 기록(ACC-005)" do
    @connection.update!(last_error_code: "190")
    draft = create_approved_draft!(images_count: 1)

    result = PostDrafts::PublishService.new(draft: draft).call

    assert_not result.ok?
    assert_equal "인스타그램 연결을 확인해 주세요", result.message
    assert_equal "temporary", draft.failure_kind
    assert_equal "approved", draft.reload.status
  end

  test "permission 오류 — failed 고정·재시도 불가(PUB-004)" do
    draft = create_approved_draft!(images_count: 1)
    stub_instagram_publish_error(account_id: ConnectionTestData::ACCOUNT_ID, code: 10,
                                 message: "not authorized to perform action")

    result = PostDrafts::PublishService.new(draft: draft).call

    assert_not result.ok?
    assert_equal "인스타 발행 권한이 없습니다 — Meta 앱에 instagram_business_content_publish 권한이 필요합니다", result.message
    assert_equal "failed", draft.reload.status
    assert_equal "permission", draft.failure_kind
    assert_not draft.retryable_failure?
  end

  test "rate_limit 오류 — failed 고정·재시도 불가(PUB-004)" do
    draft = create_approved_draft!(images_count: 1)
    stub_instagram_publish_error(account_id: ConnectionTestData::ACCOUNT_ID, code: 4)

    result = PostDrafts::PublishService.new(draft: draft).call

    assert_not result.ok?
    assert_equal "발행 한도를 초과했습니다 — 24시간 뒤에 다시 시도해 주세요", result.message
    assert_equal "failed", draft.reload.status
    assert_equal "rate_limit", draft.failure_kind
    assert_not draft.retryable_failure?
  end

  test "일시 오류 — approved로 복귀해 재발행 가능(PUB-004)" do
    draft = create_approved_draft!(images_count: 1)
    stub_instagram_publish_error(account_id: ConnectionTestData::ACCOUNT_ID, code: 2, status: 500)

    result = PostDrafts::PublishService.new(draft: draft).call

    assert_not result.ok?
    assert_equal "temporary", draft.failure_kind
    assert_equal "approved", draft.reload.status
    assert draft.retryable_failure?

    # 복귀한 approved 상태에서 다시 발행하면 성공한다.
    stub_instagram_media_container(account_id: ConnectionTestData::ACCOUNT_ID, ids: [ "child-1" ])
    stub_instagram_media_status(creation_id: "child-1", codes: [ "FINISHED" ])
    retry_result = PostDrafts::PublishService.new(draft: draft).call
    assert retry_result.ok?
    assert_equal "published", draft.reload.status
  end

  test "status ERROR — 인스타 사진 처리 실패를 temporary로 기록" do
    draft = create_approved_draft!(images_count: 1)
    stub_instagram_media_container(account_id: ConnectionTestData::ACCOUNT_ID, ids: [ "child-1" ])
    stub_instagram_media_status(creation_id: "child-1", codes: [ "ERROR" ])

    result = PostDrafts::PublishService.new(draft: draft).call

    assert_not result.ok?
    assert_equal "인스타가 사진을 처리하지 못했습니다(비율·용량 확인)", result.message
    assert_equal "temporary", draft.failure_kind
    assert_equal "approved", draft.reload.status
  end

  test "W2 — media_publish가 id 공란을 돌려주면 published로 표시하지 않는다" do
    draft = create_approved_draft!(images_count: 1, caption: "캡션")
    stub_instagram_media_container(account_id: ConnectionTestData::ACCOUNT_ID, ids: [ "child-1" ])
    stub_instagram_media_status(creation_id: "child-1", codes: [ "FINISHED" ])
    stub_instagram(:post, "v27.0/#{ConnectionTestData::ACCOUNT_ID}/media_publish", json: { "id" => "" })

    result = PostDrafts::PublishService.new(draft: draft).call

    assert_not result.ok?
    assert_equal "인스타가 발행 id를 돌려주지 않았습니다", result.message
    assert_equal "temporary", draft.reload.failure_kind
    assert_equal "approved", draft.reload.status # PUB-002 — id 확인 전 완료 표시 금지
    assert_nil draft.published_at
  end

  test "W2 — 컨테이너 생성이 id 공란을 돌려주면 즉시 일시 실패한다" do
    draft = create_approved_draft!(images_count: 1, caption: "캡션")
    stub_instagram_media_container(account_id: ConnectionTestData::ACCOUNT_ID, ids: [ "" ])

    result = PostDrafts::PublishService.new(draft: draft).call

    assert_not result.ok?
    assert_equal "인스타가 컨테이너 id를 돌려주지 않았습니다", result.message
    assert_equal "temporary", draft.reload.failure_kind
    assert_equal "approved", draft.reload.status
    assert_not_requested :get, %r{graph\.facebook\.com} # 폴링 없음 — 즉시 실패
  end

  # === 예약 발행(PUB-007 — scheduled claim) ===

  test "예약 발행 — scheduled+due 초안을 claim해 발행한다(scheduled_at은 비운다)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0)
    draft = create_approved_draft!(images_count: 1, caption: "예약 발행 캡션")
    draft.schedule!(1.minute.from_now)
    stub_instagram_media_container(account_id: ConnectionTestData::ACCOUNT_ID, ids: [ "child-1" ])
    stub_instagram_media_status(creation_id: "child-1", codes: [ "FINISHED" ])

    travel 1.minute
    result = PostDrafts::PublishService.new(draft: draft).call

    assert result.ok?
    assert_equal "published", draft.reload.status
    assert_nil draft.scheduled_at # 발행 시작 시 예약 시각 정리
  ensure
    travel_back
  end

  test "scheduled이지만 예약 시각이 미래면 상태를 바꾸지 않고 거절한다(이중 확인)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0) do
      draft = create_approved_draft!(images_count: 1)
      draft.schedule!(1.hour.from_now)

      result = PostDrafts::PublishService.new(draft: draft).call

      assert_not result.ok?
      assert_includes result.message, "예약 시각"
      assert_equal "scheduled", draft.reload.status # 상태 불변
      assert_not_nil draft.scheduled_at
      assert_nil draft.failure_kind # 사유 기록 없음 — 스캔 잡 이중 방어일 뿐
      assert_not_requested :post, %r{graph\.facebook\.com}
    end
  end

  private

  def create_approved_draft!(images_count:, caption: nil)
    attrs = { description: "사진 설명", images_count: images_count, status: "draft" }
    attrs[:caption] = caption if caption
    draft = PostDraft.create!(attrs)
    draft.approve!
    draft
  end

  # CAS 경합 패배 재현 — PostDraft.where(...).update_all이 0을 반환하도록 잠시 교체한다.
  def claim_publishing_defeated
    PostDraft.singleton_class.class_eval do
      alias_method :__where_before_cas_stub, :where
      def where(*args)
        relation = __where_before_cas_stub(*args)
        if args.last.is_a?(Hash) && Array(args.last[:status] || args.last["status"]).include?("approved")
          relation.define_singleton_method(:update_all) { |_attrs| 0 }
        end
        relation
      end
    end
    yield
  ensure
    PostDraft.singleton_class.class_eval do
      alias_method :where, :__where_before_cas_stub
      remove_method :__where_before_cas_stub
    end
  end
end
