require "test_helper"

class AdminInboxTest < ActiveSupport::TestCase
  test "counts what is waiting on a person, each with where to deal with it" do
    items = AdminInbox.new.items

    assert_equal ["Assistant suggestions", "Re-transcriptions to review", "Sign-ups to approve", "Processing problems"], items.map(&:title)
    assert(items.all? { |item| item.count.is_a?(Integer) && item.path.start_with?("/admin") })
  end

  test "counts members waiting for approval, not temporary speakers" do
    before = AdminInbox.new.items.find { |item| item.title == "Sign-ups to approve" }.count
    User.create!(name: "Nua", email: "nua@example.com", role: :student, confirmed: false)

    after = AdminInbox.new.items.find { |item| item.title == "Sign-ups to approve" }.count
    assert_equal before + 1, after
  end

  test "counts recordings abair.ie couldn't finish (#295)" do
    processing = -> { AdminInbox.new.items.find { |item| item.title == "Processing problems" } }
    assert_equal 0, processing.call.count
    assert_equal "/admin/recordings?show=processing", processing.call.path

    voice_recordings(:one).transcription_failed!("Abair API 503: Service Unavailable")
    assert_equal 1, processing.call.count
  end

  test "no suggestion when the assistant has none waiting" do
    assert_nil AdminInbox.new.next_suggestion
  end

  test "count adds up everything waiting" do
    inbox = AdminInbox.new
    assert_equal inbox.items.sum(&:count), inbox.count
  end
end
