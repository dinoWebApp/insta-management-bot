# frozen_string_literal: true

require "test_helper"

# 초안 사진 공개 서빙(F10) — 비로그인 접근 허용(SEC-001 유일 예외)·404 규약.
class UploadsControllerTest < ActionDispatch::IntegrationTest
  def setup
    @draft = PostDraft.create!(description: "고기파티 사진 설명")
    @dir = Rails.root.join("storage/uploads", @draft.image_token)
    FileUtils.mkdir_p(@dir)
    File.binwrite(File.join(@dir, "1.jpg"), "\xFF\xD8\xFF\xE0jpeg".b)
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  test "비로그인으로도 공개 사진을 내려준다 — Instagram이 읽는 경로(SEC-001 예외)" do
    get draft_image_path(@draft.image_token, 1)

    assert_response :success
    assert_equal "image/jpeg", response.media_type
    assert_equal "public, max-age=#{1.day.to_i}", response.headers["Cache-Control"]
    assert_equal "\xFF\xD8\xFF\xE0jpeg".b, response.parsed_body
  end

  test "없는 토큰은 404를 돌려준다" do
    get draft_image_path("0" * 32, 1)

    assert_response :not_found
  end

  test "토큰 형식이 32hex가 아니면 404를 돌려준다(비추측성 토큰 방어선)" do
    get draft_image_path("../etc/passwd", 1)

    assert_response :not_found
  end

  test "잘못된 장수(n)는 404를 돌려준다" do
    get draft_image_path(@draft.image_token, 0)

    assert_response :not_found

    get draft_image_path(@draft.image_token, 11)

    assert_response :not_found

    get draft_image_path(@draft.image_token, "abc")

    assert_response :not_found
  end
end
