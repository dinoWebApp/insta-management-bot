require "test_helper"

# PWA 정적 파일·레이아웃 head 태그 검증(PRD 13.4).
class PwaManifestTest < ActionDispatch::IntegrationTest
  test "manifest.webmanifest가 200으로 내려오고 필수 필드를 담는다 (13.4)" do
    get "/manifest.json"
    assert_response :success

    manifest = JSON.parse(response.body)
    assert_equal "인스타 댓글 봇", manifest["name"]
    assert_equal "standalone", manifest["display"]
    assert_equal "/", manifest["start_url"]
    assert_equal "#4f46e5", manifest["theme_color"]
    assert_equal "#f9fafb", manifest["background_color"]
    sizes = manifest["icons"].map { |icon| icon["sizes"] }
    assert_includes sizes, "192x192"
    assert_includes sizes, "512x512"
  end

  test "sw.js가 200으로 내려오고 fetch 핸들러를 담는다 (13.4)" do
    get "/sw.js"
    assert_response :success
    assert_match "addEventListener", response.body
  end

  test "아이콘 파일이 public에 존재한다 (13.4)" do
    %w[icon-192.png icon-512.png apple-touch-icon.png].each do |name|
      assert File.exist?(Rails.public_path.join(name)), "public/#{name} 이 필요하다"
    end
  end

  test "로그인 화면 HTML에 PWA head 태그가 있다 (13.4)" do
    get login_path
    assert_response :success
    assert_select 'link[rel="manifest"][href="/manifest.json"]'
    assert_select 'meta[name="theme-color"][content="#4f46e5"]'
    assert_select 'link[rel="apple-touch-icon"][href="/apple-touch-icon.png"]'
    assert_select 'meta[name="apple-mobile-web-app-capable"][content="yes"]'
    assert_select 'meta[name="apple-mobile-web-app-title"][content="인스타봇"]'
  end
end
