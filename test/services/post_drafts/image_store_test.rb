# frozen_string_literal: true

require "test_helper"

# 초안 사진 저장(F10·PUB-005) — JPEG 검증(확장자·MIME·매직바이트·8MB·장수).
class PostDrafts::ImageStoreTest < ActiveSupport::TestCase
  # 병렬 테스트 프로세스가 같은 임시 디렉터리을 지우지 않게 테스트마다 고유 tmpdir을 쓴다.
  def upload_dir
    @upload_dir
  end

  def draft
    @draft ||= PostDraft.create!(description: "고기파티 사진 설명")
  end

  def jpeg_file(name: "photo.jpg", content: "\xFF\xD8\xFF\xE0jpeg-body".b)
    FileUtils.mkdir_p(upload_dir)
    path = File.join(upload_dir, name)
    File.binwrite(path, content)
    Rack::Test::UploadedFile.new(path, "image/jpeg", original_filename: name)
  end

  setup { @upload_dir = Dir.mktmpdir("image_store_test", Rails.root.join("tmp")) }
  teardown { FileUtils.rm_rf(@upload_dir) }

  test "JPEG 파일을 <token>/1.jpg로 저장하고 images_count를 1 올린다(PUB-005)" do
    result = PostDrafts::ImageStore.save!(draft: draft, file: jpeg_file)

    assert result.ok?
    assert_equal 1, draft.images_count
    assert File.exist?(draft.image_path_on_disk(1))
  end

  test "여러 장을 저장하면 번호가 1, 2, ...로 증가한다" do
    PostDrafts::ImageStore.save!(draft: draft, file: jpeg_file(name: "a.jpg"))
    PostDrafts::ImageStore.save!(draft: draft, file: jpeg_file(name: "b.jpg"))

    assert_equal 2, draft.images_count
    assert File.exist?(draft.image_path_on_disk(2))
  end

  test "확장자가 .jpg/.jpeg가 아니면 거절한다" do
    result = PostDrafts::ImageStore.save!(draft: draft, file: jpeg_file(name: "photo.png"))

    assert_not result.ok?
    assert_equal "JPEG 사진만 업로드할 수 있습니다 (.jpg/.jpeg)", result.message
    assert_equal 0, draft.images_count
  end

  test "MIME이 image/jpeg가 아니면 거절한다" do
    file = jpeg_file
    def file.content_type = "application/octet-stream"

    result = PostDrafts::ImageStore.save!(draft: draft, file: file)

    assert_not result.ok?
    assert_equal "JPEG 사진만 업로드할 수 있습니다", result.message
  end

  test "매직바이트가 FF D8이 아니면 MIME이 jpeg라도 거절한다(PNG 위장)" do
    file = jpeg_file(name: "photo.jpg", content: "\x89PNG\r\n\x1A\ndata".b)

    result = PostDrafts::ImageStore.save!(draft: draft, file: file)

    assert_not result.ok?
    assert_includes result.message, "JPEG이 아닙니다"
    assert_equal 0, draft.images_count
  end

  test "8MB를 넘으면 거절한다" do
    big = "\xFF\xD8\xFF\xE0".b + ("\0" * (8.megabytes + 1))

    result = PostDrafts::ImageStore.save!(draft: draft, file: jpeg_file(content: big))

    assert_not result.ok?
    assert_includes result.message, "8MB"
  end

  test "10장이 찼으면 거절하고 11번째 파일을 남기지 않는다(PUB-005)" do
    10.times { |i| PostDrafts::ImageStore.save!(draft: draft, file: jpeg_file(name: "p#{i}.jpg")) }
    assert draft.images_full?

    result = PostDrafts::ImageStore.save!(draft: draft, file: jpeg_file(name: "p10.jpg"))

    assert_not result.ok?
    assert_includes result.message, "최대 10장"
    assert_not File.exist?(draft.image_path_on_disk(11))
    assert_equal 10, draft.images_count
  end
end
