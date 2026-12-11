# frozen_string_literal: true

require "test_helper"

class ToneLearningsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Rails.cache.clear # SEC-003 시도 제한 집계 초기화 — log_in_as도 create 액션을 거친다
    BotSetting.current.update!(enabled: false)
  end

  teardown do
    Rails.cache.clear
  end

  test "비로그인 POST /tone_learning은 로그인 화면으로 보내고 잡을 큐에 넣지 않는다" do
    # SEC-001 — 대시보드 화면은 로그인 없이 접근할 수 없다
    assert_enqueued_jobs 0 do
      post tone_learning_path
    end
    assert_redirected_to login_path
    assert_equal 0, enqueued_jobs_for(LearnToneJob).size
  end

  test "관리자가 없는 비로그인 POST /tone_learning은 최초 설정 화면으로 보낸다" do
    # SEC-001 · SEC-002
    Operator.delete_all
    post tone_learning_path
    assert_redirected_to new_setup_path
    assert_equal 0, enqueued_jobs_for(LearnToneJob).size
  end

  test "로그인한 수동 학습 요청은 LearnToneJob 1건을 큐잉하고 연결 화면으로 돌려보낸다" do
    # LRN-006 — 수동 실행. 잡은 큐에 쌓기만 하고 실행 시점에 외부 호출은 없다(테스트 어댑터)
    log_in_as
    assert_enqueued_with(job: LearnToneJob) do
      post tone_learning_path
    end
    assert_response :see_other
    assert_redirected_to instagram_connection_path
    assert_equal "말투를 학습하고 있습니다. 잠시 후 결과가 표시됩니다.", flash[:notice]
    assert_equal 1, enqueued_jobs_for(LearnToneJob).size # 정확히 1건
  end

  test "연결이 없어도 수동 학습 요청은 잡을 큐잉한다(잡이 멱등하게 건너뛴다)" do
    # LRN-006 — 컨트롤러는 큐잉만 한다
    log_in_as
    assert_enqueued_with(job: LearnToneJob) do
      post tone_learning_path
    end
    assert_response :see_other
  end

  private

  # 테스트 어댑터 큐에서 특정 잡의 대기 건수를 센다
  def enqueued_jobs_for(job_class)
    ActiveJob::Base.queue_adapter.enqueued_jobs.select { |job| job[:job] == job_class }
  end
end
