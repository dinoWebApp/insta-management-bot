# frozen_string_literal: true

# 초안 사진 공개 서빙(F10) — Instagram 컨테이너 생성이 공개 URL을 직접 읽으므로
# 로그인 없이 접근해야 한다(SEC-001 유일 예외 경로 — 업로드 컨트롤러만 require_login을 skip).
# 방어선은 URL의 image_token(SecureRandom.hex(16) — 32hex 비추측성)이다.
class UploadsController < ApplicationController
  # SEC-001 예외: Instagram이 사진을 읽을 수 있어야 발행이 가능하다(운영자가 만든 파일 한정).
  skip_before_action :require_login

  def show
    file = upload_path
    return head :not_found unless file && File.file?(file)

    send_file file, type: "image/jpeg", disposition: "inline",
                    filename: "#{params[:n]}.jpg"
    response.set_header("Cache-Control", "public, max-age=#{1.day.to_i}")
  end

  private

  def upload_path
    token = params[:image_token].to_s
    return unless token.match?(/\A[0-9a-f]{32}\z/)
    return unless params[:n].to_s.match?(/\A[1-9]\d*\z/)

    n = params[:n].to_i
    return if n > PostDraft::MAX_IMAGES

    # token(32hex)·n(정수)은 위 정규식으로 검증한 로컬 변수다 — Brakeman 경로 순회 경보 대응.
    File.join(Rails.root.join("storage/uploads").to_s, token, "#{n}.jpg")
  end
end
