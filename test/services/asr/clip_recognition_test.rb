# frozen_string_literal: true

require "test_helper"

module Asr
  class ClipRecognitionTest < ActiveSupport::TestCase
    # Stands in for abair.ie: keeps how long the clip it was sent is.
    class FakeClient
      attr_reader :seconds

      def recognise(path)
        @seconds = `ffprobe -v error -show_entries format=duration -of csv=p=0 #{path.shellescape}`.to_f
        {"text" => "tá mé go maith", "captpunct_applied" => false, "request_id" => "req-1"}
      end
    end

    setup do
      @recording = voice_recordings(:one)
      @recording.update_columns(duration_seconds: 60.012)
      @recording.media.attach(io: file_fixture("test-recording.mp3").open, filename: "test-recording.mp3", content_type: "audio/mpeg")
      @client = FakeClient.new
    end

    def recognise(start_seconds, end_seconds)
      ClipRecognition.new(@recording, start_seconds:, end_seconds:, client: @client).call
    end

    test "sends only the clip asked for and returns the raw Irish in the recording's time" do
      result = recognise(20, 28.5)

      assert_in_delta 8.5, @client.seconds, 0.1
      assert_equal "tá mé go maith", result[:text]
      assert_equal [@recording.id, 20.0, 28.5], result.values_at(:recording_id, :start_seconds, :end_seconds)
      assert_equal "req-1", result[:request_id]
      assert_nil result[:model]
    end

    test "changes nothing" do
      assert_no_difference ["DictionaryEntry.count", "PaperTrail::Version.count", "AsrHypothesis.count", "EntryNote.count"] do
        recognise(0, 5)
      end
    end

    test "a clip running past the end of the recording stops there" do
      result = recognise(55, 70)

      assert_equal 60.012, result[:end_seconds]
      assert_in_delta 5, @client.seconds, 0.2
    end

    test "refuses clips that are too long, backwards or outside the recording" do
      assert_raises(ClipRecognition::Error) { recognise(0, ClipRecognition::MAX_SECONDS + 1) }
      assert_raises(ClipRecognition::Error) { recognise(10, 10) }
      assert_raises(ClipRecognition::Error) { recognise(-1, 5) }
      assert_raises(ClipRecognition::Error) { recognise(61, 65) }
      assert_nil @client.seconds
    end

    test "refuses a recording with no audio" do
      @recording.media.purge

      error = assert_raises(ClipRecognition::Error) { recognise(0, 5) }
      assert_match(/no audio/, error.message)
    end

    test "passes on abair.ie's errors as its own" do
      client = Object.new
      def client.recognise(_path) = raise(Fotheidil::ApiService::Error, "Abair API 429: Daily token limit exceeded")

      error = assert_raises(ClipRecognition::Error) do
        ClipRecognition.new(@recording, start_seconds: 0, end_seconds: 5, client:).call
      end
      assert_match(/429/, error.message)
    end
  end
end
