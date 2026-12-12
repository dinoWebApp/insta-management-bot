# frozen_string_literal: true

require "test_helper"

# 답글 발송 잡 — Instagram 호출은 WebMock 스텁으로만 대체한다(PRD 12.6).
class SendRepliesJobTest < ActiveJob::TestCase
  # RPL-005 — 성공 발송 사이의 sleep 호출을 기록한다(실제 대기 없음).
  SLEEP_CALLS = []
  SLEEP_RECORDER = Module.new do
    define_method(:sleep) do |duration|
      SendRepliesJobTest::SLEEP_CALLS << duration
      nil
    end
  end
  SendRepliesJob.prepend(SLEEP_RECORDER)

  setup do
    @connection = create_connection!
    @setting = BotSetting.current
    @post = CollectionTestData.create_post!
  end

  teardown do
    travel_back
    WebMock.reset!
    SLEEP_CALLS.clear
    BotSetting.current.update!(enabled: false)
  end

  def create_reply_row!(comment: nil, mode: "auto", status: "pending", **overrides)
    comment ||= CollectionTestData.create_comment!(post: @post)
    InstagramReply.create!({
      instagram_comment: comment, text: "답변드려요", mode: mode, status: status
    }.merge(overrides))
  end

  def stub_comment_ok(comment_id, replies: [])
    stub_instagram(:get, "v27.0/#{comment_id}", json: {
      "id" => comment_id, "hidden" => false, "replies" => replies
    })
  end

  def stub_create_reply_ok(comment_id, reply_id)
    stub_instagram(:post, "v27.0/#{comment_id}/replies", json: { "id" => reply_id })
  end

  def stub_transient(comment_id, method: :get, path_suffix: "")
    stub_instagram(method, "v27.0/#{comment_id}#{path_suffix}", status: 500, json: {
      "error" => { "message" => "temporary", "type" => "Exception", "code" => 1 }
    })
  end

  test "잡은 일시 오류·한도를 5분 간격 최대 3시도로 재시도하고 재던지기 절을 둔다" do
    # RPL-009 — 재시도 상한(구조 단언)·GEN-012
    source = File.read(Rails.root.join("app/jobs/send_replies_job.rb"))
    assert_includes source, "retry_on Instagram::TransientError, Instagram::RateLimitError"
    assert_includes source, "wait: 5.minutes, attempts: 3"
    assert_includes source, "raise   # 5분 뒤 재시도"
  end

  test "연결이 끊겼으면 아무 HTTP 호출도 하지 않는다" do
    # ACC-005 — 입구 가드
    @connection.update!(status: "error", last_error_code: "190")
    reply = create_reply_row!

    assert_nothing_raised { SendRepliesJob.perform_now }

    assert_not_requested(:get, %r{\Ahttps://graph\.facebook\.com})
    assert_not_requested(:post, %r{\Ahttps://graph\.facebook\.com})
    assert_equal "pending", reply.reload.status # 아직 점유 전 — 다음 실행이 이어간다
  end

  test "auto 모드 pending — 발송해 posted로 마감한다" do
    # RPL-002 — 자동 모드는 승인 없이 대상
    comment = CollectionTestData.create_comment!(post: @post)
    reply = create_reply_row!(comment: comment)
    stub_comment_ok(comment.instagram_comment_id)
    stub_create_reply_ok(comment.instagram_comment_id, "ig-reply-1")

    SendRepliesJob.perform_now

    assert_equal "posted", reply.reload.status
    assert_equal "ig-reply-1", reply.instagram_reply_id
    assert reply.posted_at.present? # RPL-007 — 성공 응답 확인 후 기록
  end

  test "승인 모드 — 승인 전 pending은 대상이 아니고 승인된 행만 발송한다" do
    # RPL-001 — 미승인 발송 금지
    unapproved = create_reply_row!(mode: "approval")
    approved = create_reply_row!(mode: "approval", approved_at: 1.minute.ago)
    stub_comment_ok(approved.instagram_comment.instagram_comment_id)
    stub_create_reply_ok(approved.instagram_comment.instagram_comment_id, "ig-reply-2")

    SendRepliesJob.perform_now

    assert_equal "posted", approved.reload.status
    assert_equal "pending", unapproved.reload.status # 대상에서 제외
  end

  test "행의 모드는 생성 시점 기록 — 설정을 auto로 바꿔도 미승인 approval 행은 발송하지 않는다" do
    # RPL-003 — 모드 전환 소급 없음
    @setting.update!(mode: "auto")
    reply = create_reply_row!(mode: "approval", approved_at: nil)

    SendRepliesJob.perform_now

    assert_equal "pending", reply.reload.status
    assert_not_requested(:post, %r{\Ahttps://graph\.facebook\.com})
  end

  test "시간당 상한에 도달하면 남은 건을 발송하지 않고 끝낸다" do
    # RPL-006 — 상한 초과분은 다음 트리거에 이어서
    @setting.update!(hourly_send_limit: 1)
    InstagramReply.create!(
      instagram_comment: CollectionTestData.create_comment!(post: @post),
      text: "답변드려요", mode: "auto", status: "posted", posted_at: 10.minutes.ago,
      instagram_reply_id: "ig-old"
    )
    reply = create_reply_row!

    SendRepliesJob.perform_now

    assert_equal "pending", reply.reload.status
    assert_not_requested(:post, %r{\Ahttps://graph\.facebook\.com})
  end

  test "성공 발송 사이에만 10~40초 간격을 둔다" do
    # RPL-005 — 첫 건 앞에는 대기하지 않는다
    c1 = CollectionTestData.create_comment!(post: @post)
    c2 = CollectionTestData.create_comment!(post: @post)
    reply1 = create_reply_row!(comment: c1)
    reply2 = create_reply_row!(comment: c2)
    [ c1, c2 ].each do |comment|
      stub_comment_ok(comment.instagram_comment_id)
      stub_create_reply_ok(comment.instagram_comment_id, "ig-reply-#{comment.id}")
    end

    SendRepliesJob.perform_now

    assert_equal "posted", reply1.reload.status
    assert_equal "posted", reply2.reload.status
    assert_equal 1, SLEEP_CALLS.length # 2건 성공 → 사이 1회
    assert SLEEP_CALLS.first.between?(10, 40)
  end

  test "첫 건이 실패하면 그 뒤 첫 성공 앞에는 간격을 두지 않는다" do
    # RPL-005 — 실패·임시 뒤에는 대기하지 않는다
    failing = create_reply_row!
    succeeding = create_reply_row!
    stub_comment_ok(failing.instagram_comment.instagram_comment_id,
                    replies: [ { "id" => "r9", "from" => { "id" => "999", "username" => "tester" } } ]) # 계정주인 답변 있음 → 실패
    stub_comment_ok(succeeding.instagram_comment.instagram_comment_id)
    stub_create_reply_ok(succeeding.instagram_comment.instagram_comment_id, "ig-reply-3")

    SendRepliesJob.perform_now

    assert_equal "failed", failing.reload.status
    assert_equal "posted", succeeding.reload.status
    assert_equal 0, SLEEP_CALLS.length
  end

  test "일시 오류 시도 소진 — posting 잔여 행을 failed로 마감한다" do
    # RPL-009 — 5분 간격 최대 2회 재시도(총 3시도) 후 콜백 마감
    comment = CollectionTestData.create_comment!(post: @post)
    reply = create_reply_row!(comment: comment)
    stub_comment_ok(comment.instagram_comment_id)
    stub_transient(comment.instagram_comment_id, method: :post, path_suffix: "/replies")

    # 1차 실행 — 일시 오류라 posting을 유지하고 5분 뒤 재시도를 큐에 넣는다(RPL-009).
    SendRepliesJob.perform_now
    assert_equal "posting", reply.reload.status
    assert_enqueued_jobs 1, only: SendRepliesJob

    # 재시도 큐를 소진하면 retry_on 콜백이 posting 잔여 행을 failed로 마감한다.
    # 실제 재시도처럼 5분 간격으로 흘려 각 시도를 개별 실행한다 — 임대(R-2)는 재시도 간 경과해야
    # 재처리되고, 시도 소진 뒤 콜백이 posting 잔여 행을 마감한다.
    travel 6.minutes
    perform_enqueued_jobs # 재시도 1차
    travel 6.minutes
    perform_enqueued_jobs # 재시도 2차 — 시도 소진 → 콜백
    assert_equal "failed", reply.reload.status
    assert_equal "temporary", reply.failure_kind
  end

  test "재시도 실행 — 대상 댓글에 봇 답글이 이미 있으면 재발송 없이 posted로 마감한다" do
    # RPL-008 — 재시도 전 실제 게시 여부 확인(응답 id 일치 경로). posting 행은 RPL-009 간격(5분) 뒤
    # 재처리되므로 임대(R-2)가 경과한 updated_at으로 둔다.
    comment = CollectionTestData.create_comment!(post: @post)
    reply = create_reply_row!(comment: comment, status: "posting",
                              instagram_reply_id: "r-prev", approved_at: 1.minute.ago,
                              updated_at: 6.minutes.ago)
    stub_instagram(:get, "v27.0/#{comment.instagram_comment_id}", json: {
      "error" => { "message" => "temporary", "type" => "Exception", "code" => 1 }
    }, status: 500).to_return(status: 200, body: JSON.generate({
      "id" => comment.instagram_comment_id, "hidden" => false,
      "replies" => [ { "id" => "r-prev", "from" => { "id" => "999", "username" => "visitor1" } } ]
    }), headers: { "Content-Type" => "application/json" })

    SendRepliesJob.perform_now

    assert_equal "posted", reply.reload.status
    assert_equal "r-prev", reply.instagram_reply_id
    assert_not_requested(:post, %r{\Ahttps://graph\.facebook\.com})
  end

  test "성공 응답을 못 받은 임시 행 — 확인에서 봇 게시를 찾으면 posted로 마감한다" do
    # RPL-008 — 시도 시각 이후 계정주인(연결 계정) 답변은 봇 게시로 본다
    c1 = CollectionTestData.create_comment!(post: @post)
    c2 = CollectionTestData.create_comment!(post: @post)
    reply1 = create_reply_row!(comment: c1)
    reply2 = create_reply_row!(comment: c2)
    stub_comment_ok(c1.instagram_comment_id)
    stub_create_reply_ok(c1.instagram_comment_id, "ig-reply-4")
    timestamp = Time.current.strftime("%Y-%m-%dT%H:%M:%S%z")
    stub_instagram(:get, "v27.0/#{c2.instagram_comment_id}", json: {
      "error" => { "message" => "temporary", "type" => "Exception", "code" => 1 }
    }, status: 500).to_return(status: 200, body: JSON.generate({
      "id" => c2.instagram_comment_id, "hidden" => false,
      "replies" => [ { "id" => "r-unknown", "from" => {
        "id" => ConnectionTestData::ACCOUNT_ID, "username" => "tester"
      }, "timestamp" => timestamp } ]
    }), headers: { "Content-Type" => "application/json" })

    assert_nothing_raised { SendRepliesJob.perform_now }

    assert_equal "posted", reply1.reload.status
    assert_equal "posted", reply2.reload.status # confirm_posted!가 마감
    assert_equal "r-unknown", reply2.instagram_reply_id
  end

  test "점유 경쟁 — 다른 실행이 posting으로 넘긴 pending 행은 건너뛰고 발송하지 않는다" do
    # B2·GEN-011·12.3 — CAS 점유 실패(0행 갱신)는 그 행을 건너뛴다. 같은 행 2회 POST 금지
    c1 = CollectionTestData.create_comment!(post: @post)
    c2 = CollectionTestData.create_comment!(post: @post)
    reply1 = create_reply_row!(comment: c1)
    reply2 = create_reply_row!(comment: c2)
    WebMock.stub_request(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{c1.instagram_comment_id}(\?.*)?\z})
           .to_return do |_request|
      # 발송 1건 사이에 다른 실행이 reply2를 점유한 것으로 흉내 낸다
      reply2.update_column(:status, "posting")
      { status: 200, body: JSON.generate({
        "id" => c1.instagram_comment_id, "hidden" => false, "replies" => []
      }), headers: { "Content-Type" => "application/json" } }
    end
    stub_create_reply_ok(c1.instagram_comment_id, "ig-reply-race")

    SendRepliesJob.perform_now

    assert_equal "posted", reply1.reload.status
    assert_equal "posting", reply2.reload.status # 다른 실행 소유 — 건너뜀(발송 대상에서 제외)
    assert_not_requested(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{c2.instagram_comment_id}})
    assert_not_requested(:post, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{c2.instagram_comment_id}})
  end

  test "계정 제한 — 봇 정지 후 남은 pending을 발송하지 않고 잡을 마친다" do
    # C2·RPL-010 — 정지 선언 뒤 같은 배치의 발송 지속 금지(12.2)
    @setting.update!(enabled: true)
    c1 = CollectionTestData.create_comment!(post: @post)
    c2 = CollectionTestData.create_comment!(post: @post)
    reply1 = create_reply_row!(comment: c1)
    reply2 = create_reply_row!(comment: c2)
    stub_comment_ok(c1.instagram_comment_id)
    stub_instagram(:post, "v27.0/#{c1.instagram_comment_id}/replies", status: 400, json: {
      "error" => { "message" => "계정 제한", "type" => "OAuthException", "code" => 368 }
    })

    assert_nothing_raised { SendRepliesJob.perform_now }

    assert_not BotSetting.current.enabled? # stop! 호출
    assert_equal "failed", reply1.reload.status
    assert_equal "account_restricted", reply1.failure_kind
    assert_equal "pending", reply2.reload.status # 남은 건 미점유 유지
    assert_not_requested(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{c2.instagram_comment_id}})
  end

  test "발송 직전 remaining 재계산 — 상한 도달하면 같은 실행 안에서도 멈춘다" do
    # R-1·RPL-006 — 겹치는 실행이 상한을 합산 초과하지 않게 매 발송 전에 remaining을 다시 잡는다
    @setting.update!(hourly_send_limit: 2)
    InstagramReply.create!(
      instagram_comment: CollectionTestData.create_comment!(post: @post),
      text: "이전 답변", mode: "auto", status: "posted", posted_at: 10.minutes.ago,
      instagram_reply_id: "ig-old"
    ) # 직전 1시간 발송 1건 — remaining 시작값 1
    c1 = CollectionTestData.create_comment!(post: @post)
    c2 = CollectionTestData.create_comment!(post: @post)
    reply1 = create_reply_row!(comment: c1)
    reply2 = create_reply_row!(comment: c2)
    [ c1, c2 ].each do |comment|
      stub_comment_ok(comment.instagram_comment_id)
      stub_create_reply_ok(comment.instagram_comment_id, "ig-reply-#{comment.id}")
    end

    SendRepliesJob.perform_now

    assert_equal "posted", reply1.reload.status # remaining 1 > 0 — 계속
    assert_equal "pending", reply2.reload.status # 발송 뒤 remaining 0 — break
    assert_not_requested(:post, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{c2.instagram_comment_id}})
  end

  test "remaining 재계산 변별 — 실행 중 다른 실행이 상한을 채우면 두 번째 행을 발송하지 않는다" do
    # R-8·R-1·RPL-006 — remaining은 매 반복 재계산이다. 첫 행 POST 응답 사이에 다른 실행이
    # 상한(2)의 나머지 1건을 posted로 채우면 두 번째 행 앞에서 remaining 0 → break.
    # 시작 시 1회 계산한 구 구현(remaining 2 고정)이라면 두 번째 행도 발송해 이 테스트는 실패한다.
    @setting.update!(hourly_send_limit: 2)
    c1 = CollectionTestData.create_comment!(post: @post)
    c2 = CollectionTestData.create_comment!(post: @post)
    reply1 = create_reply_row!(comment: c1)
    reply2 = create_reply_row!(comment: c2)
    stub_comment_ok(c1.instagram_comment_id)
    stub_comment_ok(c2.instagram_comment_id)
    WebMock.stub_request(:post, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{c1.instagram_comment_id}/replies(\?.*)?\z})
           .to_return do |_request|
      # 첫 행 발송 사이에 다른 실행이 상한의 마지막 몫을 posted로 소진한 것으로 흉내 낸다
      concurrent = CollectionTestData.create_comment!(post: @post)
      InstagramReply.create!(
        instagram_comment: concurrent, text: "동시 실행 답변", mode: "auto",
        status: "posted", posted_at: Time.current, instagram_reply_id: "ig-concurrent"
      )
      { status: 200, body: JSON.generate({ "id" => "ig-reply-conc" }),
        headers: { "Content-Type" => "application/json" } }
    end

    SendRepliesJob.perform_now

    assert_equal "posted", reply1.reload.status
    assert_equal "pending", reply2.reload.status # 발송 뒤 remaining 0 — 두 번째 행 미발송·break
    assert_not_requested(:post, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{c2.instagram_comment_id}})
  end

  test "posting 임대가 살아있으면 다른 실행이 처리 중으로 보고 건너뛴다 (R-2·12.3)" do
    # 임대 폭(2분) 이내의 posting 행은 이전 실행이 처리 중이다 — 재확인 GET·POST 없이 skip
    comment = CollectionTestData.create_comment!(post: @post)
    reply = create_reply_row!(comment: comment, status: "posting",
                              instagram_reply_id: nil, approved_at: 1.minute.ago,
                              updated_at: 30.seconds.ago)

    SendRepliesJob.perform_now

    assert_equal "posting", reply.reload.status # 임대 소유 실행이 마감할 행 — 건드리지 않는다
    assert_not_requested(:get, %r{\Ahttps://graph\.facebook\.com})
    assert_not_requested(:post, %r{\Ahttps://graph\.facebook\.com})
  end

  test "posting 임대가 경과하면 재시도 실행이 CAS로 이어받아 발송한다 (R-2·RPL-008·009)" do
    # 임대(2분) 경과 posting 행 — 5분 간격 재시도 실행이 정상 처리한다
    comment = CollectionTestData.create_comment!(post: @post)
    reply = create_reply_row!(comment: comment, status: "posting",
                              approved_at: 1.minute.ago, updated_at: 6.minutes.ago)
    stub_comment_ok(comment.instagram_comment_id)
    stub_create_reply_ok(comment.instagram_comment_id, "ig-reply-lease")

    SendRepliesJob.perform_now

    assert_equal "posted", reply.reload.status
    assert_equal "ig-reply-lease", reply.instagram_reply_id
  end
end
