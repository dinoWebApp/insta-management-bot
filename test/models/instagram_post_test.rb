# frozen_string_literal: true

require "test_helper"

class InstagramPostTest < ActiveSupport::TestCase
  setup do
    travel_to Time.current
  end

  teardown do
    travel_back
    WebMock.reset!
  end

  test "instagram_media_id가 없으면 저장하지 않는다" do
    # 11.2 — 필수 열 검증
    post = InstagramPost.new(instagram_media_id: nil, instagram_account_id: CollectionTestData.account_id, posted_at: Time.current)
    assert post.invalid?
    assert post.errors.of_kind?(:instagram_media_id, :blank)
  end

  test "같은 instagram_media_id는 두 번 저장하지 않는다" do
    # COL-002 — 게시글 유일성
    existing = CollectionTestData.create_post!
    duplicate = InstagramPost.new(instagram_media_id: existing.instagram_media_id,
                                  instagram_account_id: CollectionTestData.account_id, posted_at: Time.current)
    assert duplicate.invalid?
    assert duplicate.errors.of_kind?(:instagram_media_id, :taken)
  end

  test "instagram_account_id와 posted_at이 없으면 저장하지 않는다" do
    # 11.2 — 필수 열 검증
    post = InstagramPost.new(instagram_media_id: "m-x", instagram_account_id: nil, posted_at: nil)
    assert post.invalid?
    assert post.errors.of_kind?(:instagram_account_id, :blank)
    assert post.errors.of_kind?(:posted_at, :blank)
  end

  test "for_account는 계정 ID가 같은 게시글만 돌려준다" do
    # ACC-006 — 수집 범위는 게시글의 계정 ID로 정한다
    mine = CollectionTestData.create_post!
    CollectionTestData.create_post!(instagram_account_id: "other-account")
    assert_equal [ mine.id ], InstagramPost.for_account(CollectionTestData.account_id).pluck(:id)
  end

  test "posted_since 이후 게시글만 돌려주고 최신순으로 정렬한다" do
    # COL-003 — 대상 기간
    old = CollectionTestData.create_post!(posted_at: 40.days.ago)
    boundary = CollectionTestData.create_post!(posted_at: 30.days.ago)
    recent = CollectionTestData.create_post!(posted_at: 1.day.ago)

    assert_includes InstagramPost.posted_since(30.days.ago).pluck(:id), boundary.id # 경계 — 정확히 30일 전 포함
    assert_not_includes InstagramPost.posted_since(30.days.ago).pluck(:id), old.id
    assert_equal [ recent.id, boundary.id, old.id ], InstagramPost.newest_first.pluck(:id)
  end

  test "story?는 게시물 유형이 STORY면 참이다(대소문자 무시)" do
    # COL-003 — 스토리 제외
    assert CollectionTestData.create_post!(media_product_type: "STORY").story?
    assert CollectionTestData.create_post!(media_product_type: "story").story?
    assert_not CollectionTestData.create_post!(media_product_type: "FEED").story?
    assert_not CollectionTestData.create_post!(media_product_type: nil).story?
  end

  test "refresh_due? — 한 번도 조회하지 않았거나 커서가 남았거나 1시간이 지났으면 참이다" do
    # COL-007 — 새로고침 1시간 경계
    never = CollectionTestData.create_post!
    assert never.refresh_due?(at: Time.current)

    fresh = CollectionTestData.create_post!(scanned_at: 30.minutes.ago)
    assert_not fresh.refresh_due?(at: Time.current) # 아직 1시간 안 됨
    assert fresh.refresh_due?(at: 31.minutes.from_now) # 경계 — 1시간 지나면 대상

    capped = CollectionTestData.create_post!(scanned_at: 1.minute.ago, scan_cursor: "cur1")
    assert capped.refresh_due?(at: Time.current) # 커서가 남으면 계속 대상
  end

  test "change_scan_due? — 커서가 남으면 대상이 아니고, 저장값과 API 값이 다를 때만 대상이다" do
    # COL-007 — 변경 감지(nil과 0은 다른 값)
    unknown = CollectionTestData.create_post!(comments_count: nil)
    assert unknown.change_scan_due?(api_count: 0) # nil != 0

    same = CollectionTestData.create_post!(comments_count: 3)
    assert_not same.change_scan_due?(api_count: 3)
    assert same.change_scan_due?(api_count: 4)

    capped = CollectionTestData.create_post!(comments_count: 3, scan_cursor: "cur1")
    assert_not capped.change_scan_due?(api_count: 9) # 커서가 남으면 변경 조회 대상 아님 — 이어 보기가 우선
  end

  test "change_scan_due? — API가 댓글 수를 주지 않으면(nil) 비교할 수 없어 대상이 아니다" do
    # COL-007 — 값 모름은 새로고침 판정에 맡긴다(매 주기 변경 조회를 일으키지 않는다)
    never_scanned = CollectionTestData.create_post!(comments_count: nil)
    assert_not never_scanned.change_scan_due?(api_count: nil)

    scanned = CollectionTestData.create_post!(comments_count: 3, scanned_at: 10.minutes.ago)
    assert_not scanned.change_scan_due?(api_count: nil) # 값 모름 — 새로고침 시각이 되면 새로고침으로 본다
    assert scanned.refresh_due?(at: 1.hour.from_now)
  end

  test "scan_retryable? — 실패한 적이 없거나 일시 오류면 바로, 그 외는 1시간 뒤에 가능하다" do
    # COL-008 — 재시도 경계(1시간)
    clean = CollectionTestData.create_post!
    assert clean.scan_retryable?(at: Time.current)

    transient = CollectionTestData.create_post!(scan_error_code: "transient", scan_failed_at: Time.current)
    assert transient.scan_retryable?(at: Time.current) # 일시 오류는 다음 주기에 바로

    blocked = CollectionTestData.create_post!(scan_error_code: "100", scan_failed_at: Time.current)
    assert_not blocked.scan_retryable?(at: Time.current)
    assert_not blocked.scan_retryable?(at: 59.minutes.from_now)
    assert blocked.scan_retryable?(at: 1.hour.from_now) # 경계 — 정확히 1시간 뒤
  end

  test "record_scan_failure!는 오류 코드와 실패 시각을 기록한다" do
    # COL-008
    post = CollectionTestData.create_post!
    post.record_scan_failure!(code: 190, at: Time.current)
    assert_equal "190", post.reload.scan_error_code
    assert_in_delta Time.current, post.scan_failed_at, 1.second
  end
end
