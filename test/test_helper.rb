ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

# Z.ai 클라이언트 초기화용 더미 키 — 잡 등 실제 ZAi::Client.new를 만드는 테스트가
# CI(키 없는 환경)에서 ConfigurationError로 깨지지 않게 한다(HTTP는 WebMock이 가로챈다).
Rails.application.credentials.config[:z_ai] ||= { api_key: "test-dummy-key" }
Rails.application.credentials.instance_variable_set(:@options, nil) # Rails 8.1 credentials 캐시 재구성

# WebMock 4는 require만으로 Net::HTTP를 가로채지 않는다 — webmock/minitest가 WebMock.enable!까지 호출한다.
require "webmock/minitest"

# 외부 API(Instagram·Z.ai) 실호출을 테스트에서 원천 차단한다(PRD 12.6). localhost는 시스템 테스트용으로 허용.
WebMock.disable_net_connect!(allow_localhost: true)

Dir[Rails.root.join("test/support/**/*.rb")].sort.each { |path| require path }

# 공유 테스트 계정 비밀번호 — test/fixtures/operators.yml(운영자 픽스처)의 해시와 짝을 이룬다.
TEST_PASSWORD = "password-1234"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used by all tests here...
  end
end

class ActionDispatch::IntegrationTest
  # SEC-003 rate_limit 카운터(캐시)는 테스트 간 누적된다 — travel_to로 시간을 고정한 테스트에서는
  # 3분 창이 만료되지 않아 10회를 넘긴 로그인이 429로 막힌다. 통합 테스트마다 비운다(테스트 내
  # 로그인 반복 시나리오의 429 검증은 테스트 안에서 자체적으로 이뤄진다 — sessions_controller_test).
  def setup
    super
    Rails.cache.clear
  end

  # 로그인 상태를 만든다. 기본값은 운영자 픽스처(admin).
  def log_in_as(operator = operators(:admin))
    post session_path, params: { session: { login_id: operator.login_id, password: TEST_PASSWORD } }
  end
end
