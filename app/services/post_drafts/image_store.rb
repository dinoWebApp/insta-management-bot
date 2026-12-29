# frozen_string_literal: true

module PostDrafts
  # 초안 사진 저장(F10·PUB-005) — 업로드 파일을 검증해 storage/uploads/<image_token>/<n>.jpg로
  # 저장하고 images_count를 늘린다. Active Storage 미사용(Batch A 결정).
  # 검증: JPEG 확장자·MIME + 매직바이트 FF D8 + 8MB 이하 + 장수 1~10.
  # 검증 실패는 예외가 아니라 Result(ok?: false, message:)로 돌려 화면에서 한글 안내를 보여준다.
  class ImageStore
    MAX_BYTES = 8.megabytes
    JPEG_EXTENSION = %w[.jpg .jpeg].freeze
    JPEG_CONTENT_TYPE = "image/jpeg"

    Result = Struct.new(:success, :message, keyword_init: true) do
      def ok? = success
    end

    class << self
      # file: ActionDispatch::Http::UploadedFile. 성공 시 Result(ok?: true),
      # 실패 시 Result(ok?: false, message: "한글 안내")를 반환한다.
      def save!(draft:, file:)
        return reject("JPEG 사진만 업로드할 수 있습니다 (.jpg/.jpeg)") unless valid_extension?(file)
        return reject("JPEG 사진만 업로드할 수 있습니다") unless valid_content_type?(file)
        return reject("파일 크기는 8MB 이하로 올려주세요") unless valid_size?(file)
        return reject("JPEG 사진만 업로드할 수 있습니다 (파일 내용이 JPEG이 아닙니다)") unless valid_magic_bytes?(file)
        return reject("사진은 최대 #{PostDraft::MAX_IMAGES}장까지 올릴 수 있습니다") if draft.images_full?

        n = draft.images_count + 1
        FileUtils.mkdir_p(File.dirname(draft.image_path_on_disk(n)))
        FileUtils.cp(file.path, draft.image_path_on_disk(n))
        draft.update!(images_count: n)
        Result.new(success: true, message: nil)
      rescue StandardError
        # 파일 복사 도중 실패했으면 흔적을 남기지 않는다(멱등 — 재시도 가능).
        FileUtils.rm_f(draft.image_path_on_disk(draft.images_count + 1)) rescue nil
        reject("사진 저장 중 문제가 발생했습니다. 다시 시도해 주세요")
      end

      private

      def reject(message)
        Result.new(success: false, message: message)
      end

      def valid_extension?(file)
        JPEG_EXTENSION.include?(File.extname(file.original_filename.to_s).downcase)
      end

      def valid_content_type?(file)
        file.content_type.to_s.downcase == JPEG_CONTENT_TYPE
      end

      def valid_size?(file)
        File.size(file.path) <= MAX_BYTES
      end

      # JPEG는 첫 2바이트가 FF D8(SOI)이다 — MIME 위장 파일을 걸러낸다.
      def valid_magic_bytes?(file)
        File.open(file.path, "rb") { |f| f.read(2) } == "\xFF\xD8".b
      end
    end
  end
end
