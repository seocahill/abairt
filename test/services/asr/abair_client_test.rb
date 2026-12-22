require "test_helper"

class Asr::AbairClientTest < ActiveSupport::TestCase
  test "returns the utterance from the response" do
    AudioBlob.stubs(:wav_base64).returns("x")
    Net::HTTP.any_instance.stubs(:request).returns(stub(code: "200", body: {transcriptions: [{utterance: "dia duit"}]}.to_json))
    assert_equal "dia duit", Asr::AbairClient.transcribe("f.wav")
  end

  test "returns nil on failure" do
    AudioBlob.stubs(:wav_base64).raises("boom")
    assert_nil Asr::AbairClient.transcribe("f.wav")
  end

  test "raises RateLimited on a 429 or 503, without sleeping, for the job to retry" do
    AudioBlob.stubs(:wav_base64).returns("x")
    Asr::AbairClient.any_instance.expects(:sleep).never

    %w[429 503].each do |code|
      Net::HTTP.any_instance.stubs(:request).returns(stub(code:, body: "busy"))

      error = assert_raises(Asr::AbairClient::RateLimited) { Asr::AbairClient.transcribe("f.wav") }
      assert_equal "abair.ie API #{code}", error.message
    end
  end

  test "returns nil on a server error" do
    AudioBlob.stubs(:wav_base64).returns("x")
    Net::HTTP.any_instance.stubs(:request).returns(stub(code: "500", body: "<html>Internal Server Error</html>"))

    assert_nil Asr::AbairClient.transcribe("f.wav")
  end

  test "returns nil on malformed JSON" do
    AudioBlob.stubs(:wav_base64).returns("x")
    Net::HTTP.any_instance.stubs(:request).returns(stub(code: "200", body: "{not json"))

    assert_nil Asr::AbairClient.transcribe("f.wav")
  end
end
